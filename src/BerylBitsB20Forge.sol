// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IBerylBitsB20Like} from "./interfaces/IBerylBitsB20Like.sol";
import {IBerylBitsCurveSellLike} from "./interfaces/IBerylBitsCurveSellLike.sol";
import {BerylBitsB20NFT} from "./BerylBitsB20NFT.sol";

/// @notice Immutable forge that bridges the B20 primitive to its NFT representation via
/// a two-step commit/reveal so trait rarity cannot be sniped from the mempool.
contract BerylBitsB20Forge {
    using SafeERC20 for IERC20;

    uint256 public constant UNIT = 1 ether;
    uint256 public constant MAX_SHARED_UNITS = 10_000;
    /// @dev Caps the mint loop in `reveal` so it can never exceed a safe block gas budget,
    /// regardless of how the underlying chain's gas limit moves over the contract's lifetime.
    /// ~48k gas per NFT mint observed in testing; 100 units keeps `reveal` well under 5M gas.
    uint256 public constant MAX_COMMIT_QUANTITY = 100;
    bytes32 public constant MEMO_FORGE_REVEAL = keccak256("BERYL_BITS_FORGE_REVEAL");
    bytes32 public constant MEMO_REDEEM = keccak256("BERYL_BITS_REDEEM");
    bytes32 public constant MEMO_REDEEM_AND_SELL = keccak256("BERYL_BITS_REDEEM_AND_SELL");

    IBerylBitsB20Like public immutable token;
    BerylBitsB20NFT public immutable nft;
    IBerylBitsCurveSellLike public immutable curve;

    struct Commitment {
        address user;
        uint96 quantity;
        uint256 commitBlock;
        bool settled;
    }

    mapping(uint256 => Commitment) public commitments;
    uint256 public nextCommitmentId;
    uint256 public totalCommittedUnits;

    bool private _entered;

    error AmountZero();
    error EmptyRedeem();
    error ZeroAddress();
    error QuantityOverflow();
    error QuantityExceedsCommitLimit(uint256 requested, uint256 maxAllowed);
    error SupplyExceeded();
    error CommitmentNotFound();
    error CommitmentAlreadySettled();
    error CommitmentNotOwner();
    error RevealTooEarly();
    error RevealWindowExpired();
    error ReclaimNotYetAvailable();

    event ForgeCommitted(uint256 indexed commitmentId, address indexed user, uint256 quantity, uint256 commitBlock);
    event ForgeRevealed(uint256 indexed commitmentId, address indexed user, uint256 quantity, uint256 firstTokenId);
    event ForgeReclaimed(uint256 indexed commitmentId, address indexed user, uint256 quantity);

    modifier nonReentrant() {
        require(!_entered, "REENTRANCY");
        _entered = true;
        _;
        _entered = false;
    }

    constructor(address token_, address nft_, address curve_) {
        if (token_ == address(0) || nft_ == address(0) || curve_ == address(0)) revert ZeroAddress();
        token = IBerylBitsB20Like(token_);
        nft = BerylBitsB20NFT(nft_);
        curve = IBerylBitsCurveSellLike(curve_);
    }

    function b20Primitive() external view returns (address) {
        return address(token);
    }

    function nftRepresentation() external view returns (address) {
        return address(nft);
    }

    function fungibleSupplyUnits() public view returns (uint256) {
        return token.totalSupply() / UNIT;
    }

    function nonFungibleSupplyUnits() public view returns (uint256) {
        return nft.liveSupply();
    }

    function totalRepresentedUnits() public view returns (uint256) {
        return fungibleSupplyUnits() + nonFungibleSupplyUnits();
    }

    function curveOutstandingUnits() public view returns (uint256) {
        return curve.marketOutstandingUnits();
    }

    function primitiveInvariantHolds() external view returns (bool) {
        return totalRepresentedUnits() == curve.marketOutstandingUnits();
    }

    /// @notice Escrow B20 units and record a commitment. The trait seed is bound to the
    /// hash of this commit block, which is unknown to the caller at submission time.
    function commitForge(uint256 quantity) external nonReentrant returns (uint256 commitmentId) {
        if (quantity == 0) revert AmountZero();
        if (quantity > type(uint96).max) revert QuantityOverflow();
        if (quantity > MAX_COMMIT_QUANTITY) revert QuantityExceedsCommitLimit(quantity, MAX_COMMIT_QUANTITY);
        if (nft.liveSupply() + totalCommittedUnits + quantity > MAX_SHARED_UNITS) revert SupplyExceeded();

        commitmentId = ++nextCommitmentId;
        commitments[commitmentId] =
            Commitment({user: msg.sender, quantity: uint96(quantity), commitBlock: block.number, settled: false});
        totalCommittedUnits += quantity;

        IERC20(address(token)).safeTransferFrom(msg.sender, address(this), quantity * UNIT);

        emit ForgeCommitted(commitmentId, msg.sender, quantity, block.number);
    }

    /// @notice Finalize a commitment by burning the escrow and minting NFTs with a seed
    /// bound to the commit block hash. Anyone can trigger reveal so the outcome cannot be
    /// selectively abandoned by the committer without also incurring the 256-block wait.
    function reveal(uint256 commitmentId) external nonReentrant returns (uint256 firstTokenId) {
        Commitment storage c = commitments[commitmentId];
        if (c.user == address(0)) revert CommitmentNotFound();
        if (c.settled) revert CommitmentAlreadySettled();
        if (block.number <= c.commitBlock) revert RevealTooEarly();
        bytes32 bh = blockhash(c.commitBlock);
        if (bh == bytes32(0)) revert RevealWindowExpired();

        uint256 quantity = c.quantity;
        address user = c.user;
        c.settled = true;
        totalCommittedUnits -= quantity;

        token.burnWithMemo(quantity * UNIT, MEMO_FORGE_REVEAL);

        bytes32 seedSalt = keccak256(abi.encode(bh, commitmentId));
        firstTokenId = nft.mintFromForge(user, quantity, seedSalt);

        emit ForgeRevealed(commitmentId, user, quantity, firstTokenId);
    }

    /// @notice Recover escrowed B20 for a commitment whose reveal window has expired.
    /// Only callable by the committer, only once, and only after `blockhash(commitBlock)`
    /// has fallen off the 256-block window so reveal is genuinely unreachable.
    function reclaim(uint256 commitmentId) external nonReentrant {
        Commitment storage c = commitments[commitmentId];
        if (c.user == address(0)) revert CommitmentNotFound();
        if (c.settled) revert CommitmentAlreadySettled();
        if (msg.sender != c.user) revert CommitmentNotOwner();
        if (block.number <= c.commitBlock) revert ReclaimNotYetAvailable();
        if (blockhash(c.commitBlock) != bytes32(0)) revert ReclaimNotYetAvailable();

        uint256 quantity = c.quantity;
        c.settled = true;
        totalCommittedUnits -= quantity;

        IERC20(address(token)).safeTransfer(c.user, quantity * UNIT);

        emit ForgeReclaimed(commitmentId, c.user, quantity);
    }

    function redeem(uint256[] calldata tokenIds) external nonReentrant {
        uint256 quantity = tokenIds.length;
        if (quantity == 0) revert EmptyRedeem();

        for (uint256 i = 0; i < quantity; ++i) {
            nft.burnFromForge(msg.sender, tokenIds[i]);
        }

        token.mintWithMemo(msg.sender, quantity * UNIT, MEMO_REDEEM);
    }

    function redeemAndSell(uint256[] calldata tokenIds, uint256 minPayout) external nonReentrant {
        uint256 quantity = tokenIds.length;
        if (quantity == 0) revert EmptyRedeem();
        IBerylBitsCurveSellLike curve_ = curve;

        for (uint256 i = 0; i < quantity; ++i) {
            nft.burnFromForge(msg.sender, tokenIds[i]);
        }

        uint256 amount = quantity * UNIT;
        token.mintWithMemo(address(this), amount, MEMO_REDEEM_AND_SELL);
        IERC20(address(token)).forceApprove(address(curve_), amount);
        curve_.sellTo(quantity, minPayout, msg.sender);
        IERC20(address(token)).forceApprove(address(curve_), 0);
    }
}
