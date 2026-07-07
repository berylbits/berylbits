// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IBerylBitsB20Like} from "./interfaces/IBerylBitsB20Like.sol";

contract BerylBitsB20Curve {
    using SafeERC20 for IERC20;

    uint256 public constant UNIT = 1 ether;
    uint256 public constant BUY_FEE_BPS = 800;
    uint256 public constant SELL_PAYOUT_BPS = 9_200;
    uint256 public constant BPS_DENOMINATOR = 10_000;
    uint256 public constant PUBLIC_UNITS = 10_000;
    bytes32 public constant MEMO_CURVE_BUY = keccak256("BERYL_BITS_CURVE_BUY");
    bytes32 public constant MEMO_CURVE_SELL = keccak256("BERYL_BITS_CURVE_SELL");

    uint256[8] internal _bandCeilings;
    uint256[8] internal _bandPrices;

    IBerylBitsB20Like public immutable token;
    address public immutable treasury;
    uint256 public marketOutstandingUnits;
    bool public tradingPaused;

    bool private _entered;

    error AmountZero();
    error PublicCapExceeded();
    error InsufficientPayment(uint256 required, uint256 provided);
    error InsufficientLiquidity(uint256 required, uint256 available);
    error EtherTransferFailed();
    error RescueWouldBreakLiabilities(uint256 requested, uint256 excess);
    error CannotRescueB20();
    error CostExceedsMaximum(uint256 cost, uint256 maxCost);
    error PayoutBelowMinimum(uint256 payout, uint256 minPayout);
    error ZeroAddress();
    error NotTreasury();
    error TradingPaused();

    event TradingPauseChanged(bool paused);

    modifier nonReentrant() {
        require(!_entered, "REENTRANCY");
        _entered = true;
        _;
        _entered = false;
    }

    modifier onlyTreasury() {
        if (msg.sender != treasury) revert NotTreasury();
        _;
    }

    modifier whenTrading() {
        if (tradingPaused) revert TradingPaused();
        _;
    }

    constructor(address token_, address treasury_) {
        if (token_ == address(0) || treasury_ == address(0)) revert ZeroAddress();
        token = IBerylBitsB20Like(token_);
        treasury = treasury_;
        _bandCeilings = [uint256(1_250), 2_500, 3_750, 5_000, 6_250, 7_500, 8_750, 10_000];
        _bandPrices = [
            uint256(0.0005 ether),
            0.00065 ether,
            0.00085 ether,
            0.0011 ether,
            0.0014 ether,
            0.0018 ether,
            0.0023 ether,
            0.003 ether
        ];
    }

    function quoteBuy(uint256 unitCount) public view returns (uint256) {
        if (unitCount == 0) revert AmountZero();
        if (marketOutstandingUnits + unitCount > PUBLIC_UNITS) revert PublicCapExceeded();
        return _quoteAscending(marketOutstandingUnits, unitCount);
    }

    function quoteSell(uint256 unitCount) public view returns (uint256) {
        if (unitCount == 0) revert AmountZero();
        if (unitCount > marketOutstandingUnits) revert PublicCapExceeded();
        return _quoteDescending(marketOutstandingUnits, unitCount);
    }

    function curveLiability() public view returns (uint256) {
        if (marketOutstandingUnits == 0) return 0;
        return quoteSell(marketOutstandingUnits);
    }

    function excessETH() public view returns (uint256) {
        uint256 liability = curveLiability();
        if (address(this).balance <= liability) return 0;
        return address(this).balance - liability;
    }

    function pauseTrading() external onlyTreasury {
        tradingPaused = true;
        emit TradingPauseChanged(true);
    }

    function unpauseTrading() external onlyTreasury {
        tradingPaused = false;
        emit TradingPauseChanged(false);
    }

    function buy(uint256 unitCount) external payable nonReentrant whenTrading {
        _buy(unitCount, type(uint256).max);
    }

    function buy(uint256 unitCount, uint256 maxCost) external payable nonReentrant whenTrading {
        _buy(unitCount, maxCost);
    }

    function sell(uint256 unitCount) external nonReentrant whenTrading {
        _sell(unitCount, 0, msg.sender);
    }

    function sell(uint256 unitCount, uint256 minPayout) external nonReentrant whenTrading {
        _sell(unitCount, minPayout, msg.sender);
    }

    function sellTo(uint256 unitCount, uint256 minPayout, address payoutRecipient) external nonReentrant whenTrading {
        if (payoutRecipient == address(0)) revert ZeroAddress();
        _sell(unitCount, minPayout, payoutRecipient);
    }

    function _buy(uint256 unitCount, uint256 maxCost) internal {
        uint256 totalCost = quoteBuy(unitCount);
        if (totalCost > maxCost) revert CostExceedsMaximum(totalCost, maxCost);
        if (msg.value < totalCost) revert InsufficientPayment(totalCost, msg.value);

        marketOutstandingUnits += unitCount;
        token.mintWithMemo(msg.sender, unitCount * UNIT, MEMO_CURVE_BUY);

        uint256 treasuryFee = (totalCost * BUY_FEE_BPS) / BPS_DENOMINATOR;
        if (treasuryFee != 0) _sendETH(treasury, treasuryFee);

        uint256 refund = msg.value - totalCost;
        if (refund != 0) _sendETH(msg.sender, refund);
    }

    function _sell(uint256 unitCount, uint256 minPayout, address payoutRecipient) internal {
        uint256 payout = quoteSell(unitCount);
        if (payout < minPayout) revert PayoutBelowMinimum(payout, minPayout);
        if (address(this).balance < payout) revert InsufficientLiquidity(payout, address(this).balance);

        IERC20(address(token)).safeTransferFrom(msg.sender, address(this), unitCount * UNIT);
        token.burnWithMemo(unitCount * UNIT, MEMO_CURVE_SELL);
        marketOutstandingUnits -= unitCount;

        _sendETH(payoutRecipient, payout);
    }

    function rescueExcessETH(address payable to, uint256 amount) external onlyTreasury nonReentrant {
        if (to == address(0)) revert ZeroAddress();
        uint256 excess = excessETH();
        if (amount > excess) revert RescueWouldBreakLiabilities(amount, excess);
        _sendETH(to, amount);
    }

    function rescueERC20(address asset, address to, uint256 amount) external onlyTreasury {
        if (asset == address(0) || to == address(0)) revert ZeroAddress();
        if (asset == address(token)) revert CannotRescueB20();
        IERC20(asset).safeTransfer(to, amount);
    }

    function bandCeilings() external view returns (uint256[8] memory) {
        return _bandCeilings;
    }

    function bandPrices() external view returns (uint256[8] memory) {
        return _bandPrices;
    }

    function _quoteAscending(uint256 startUnits, uint256 amount) internal view returns (uint256 totalCost) {
        uint256 remaining = amount;
        uint256 cursor = startUnits;

        for (uint256 i = 0; i < _bandCeilings.length && remaining != 0; ++i) {
            if (cursor >= _bandCeilings[i]) continue;
            uint256 availableInBand = _bandCeilings[i] - cursor;
            uint256 unitsInBand = remaining < availableInBand ? remaining : availableInBand;
            totalCost += unitsInBand * _bandPrices[i];
            cursor += unitsInBand;
            remaining -= unitsInBand;
        }
    }

    function _quoteDescending(uint256 startUnits, uint256 amount) internal view returns (uint256 totalPayout) {
        uint256 remaining = amount;
        uint256 cursor = startUnits;

        for (uint256 i = _bandCeilings.length; i > 0 && remaining != 0; --i) {
            uint256 bandIndex = i - 1;
            uint256 bandFloor = bandIndex == 0 ? 0 : _bandCeilings[bandIndex - 1];
            if (cursor <= bandFloor) continue;

            uint256 usedInBand = cursor - bandFloor;
            uint256 unitsInBand = remaining < usedInBand ? remaining : usedInBand;
            uint256 sellPrice = (_bandPrices[bandIndex] * SELL_PAYOUT_BPS) / BPS_DENOMINATOR;
            totalPayout += unitsInBand * sellPrice;
            cursor -= unitsInBand;
            remaining -= unitsInBand;
        }
    }

    function _sendETH(address to, uint256 amount) internal {
        (bool sent,) = to.call{value: amount}("");
        if (!sent) revert EtherTransferFailed();
    }

    receive() external payable {}
}
