// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {BerylBitsB20Token} from "../src/BerylBitsB20Token.sol";
import {BerylBitsB20Curve} from "../src/BerylBitsB20Curve.sol";
import {BerylBitsB20Forge} from "../src/BerylBitsB20Forge.sol";
import {BerylBitsB20NFT} from "../src/BerylBitsB20NFT.sol";

contract BerylBitsImmutableFlowTest is Test {
    bytes32 internal constant MEMO_TOPIC = keccak256("Memo(address,bytes32)");

    BerylBitsB20Token internal token;
    BerylBitsB20Token internal otherToken;
    BerylBitsB20Curve internal curve;
    BerylBitsB20Forge internal forge;
    BerylBitsB20NFT internal nft;

    address internal admin = address(0xA11CE);
    address internal treasury = address(0xBEEF);
    address internal alice = address(0xCAFE);
    address internal bob = address(0xB0B);

    function setUp() external {
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
        vm.deal(admin, 100 ether);

        token = new BerylBitsB20Token(admin);
        otherToken = new BerylBitsB20Token(admin);

        curve = new BerylBitsB20Curve(address(token), treasury);
        nft = new BerylBitsB20NFT();
        forge = new BerylBitsB20Forge(address(token), address(nft), address(curve));
        nft.bindForge(address(forge));

        vm.startPrank(admin);
        token.grantRole(token.MINT_ROLE(), address(curve));
        token.grantRole(token.BURN_ROLE(), address(curve));
        token.grantRole(token.MINT_ROLE(), address(forge));
        token.grantRole(token.BURN_ROLE(), address(forge));
        otherToken.grantRole(otherToken.MINT_ROLE(), admin);
        otherToken.mint(address(curve), 10 ether);
        vm.stopPrank();
    }

    // ---------- helpers ----------

    function _commitAndReveal(address user, uint256 quantity)
        internal
        returns (uint256 commitmentId, uint256 firstTokenId)
    {
        vm.startPrank(user);
        token.approve(address(forge), quantity * 1 ether);
        commitmentId = forge.commitForge(quantity);
        vm.stopPrank();
        vm.roll(block.number + 1);
        firstTokenId = forge.reveal(commitmentId);
    }

    function _mintSaltForTest(bytes32) internal pure returns (bytes32) {
        return keccak256("test-mint-salt");
    }

    // ---------- flow ----------

    function testImmutableFullRoundTripAndBurns() external {
        assertEq(token.balanceOf(admin), 0);
        assertEq(token.totalSupply(), 0);
        assertEq(forge.b20Primitive(), address(token));
        assertEq(forge.nftRepresentation(), address(nft));
        assertEq(forge.totalRepresentedUnits(), 0);
        assertEq(forge.curveOutstandingUnits(), 0);
        assertTrue(forge.primitiveInvariantHolds());

        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);

        assertEq(token.balanceOf(alice), 1 ether);
        assertEq(token.totalSupply(), 1 ether);
        assertEq(curve.marketOutstandingUnits(), 1);
        assertEq(forge.fungibleSupplyUnits(), 1);
        assertEq(forge.nonFungibleSupplyUnits(), 0);
        assertEq(forge.totalRepresentedUnits(), 1);
        assertEq(forge.curveOutstandingUnits(), 1);
        assertTrue(forge.primitiveInvariantHolds());
        assertEq(treasury.balance, 0.00004 ether);
        assertEq(address(curve).balance, 0.00046 ether);

        (, uint256 firstTokenId) = _commitAndReveal(alice, 1);
        assertEq(firstTokenId, 1);

        assertEq(token.balanceOf(alice), 0);
        assertEq(token.totalSupply(), 0);
        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.liveSupply(), 1);
        assertEq(curve.marketOutstandingUnits(), 1);
        assertEq(forge.fungibleSupplyUnits(), 0);
        assertEq(forge.nonFungibleSupplyUnits(), 1);
        assertEq(forge.totalRepresentedUnits(), 1);
        assertEq(forge.totalCommittedUnits(), 0);
        assertTrue(forge.primitiveInvariantHolds());

        uint256[] memory ids = new uint256[](1);
        ids[0] = 1;
        vm.prank(alice);
        forge.redeem(ids);

        assertEq(token.balanceOf(alice), 1 ether);
        assertEq(token.totalSupply(), 1 ether);
        assertEq(nft.liveSupply(), 0);
        assertEq(forge.fungibleSupplyUnits(), 1);
        assertEq(forge.nonFungibleSupplyUnits(), 0);
        assertEq(forge.totalRepresentedUnits(), 1);
        assertTrue(forge.primitiveInvariantHolds());
        vm.expectRevert(BerylBitsB20NFT.NonexistentToken.selector);
        nft.ownerOf(1);

        vm.startPrank(alice);
        token.approve(address(curve), 1 ether);
        uint256 payout = curve.quoteSell(1);
        uint256 balanceBefore = alice.balance;
        curve.sell(1);
        vm.stopPrank();

        assertEq(payout, 0.00046 ether);
        assertEq(alice.balance, balanceBefore + payout);
        assertEq(token.balanceOf(alice), 0);
        assertEq(token.totalSupply(), 0);
        assertEq(curve.marketOutstandingUnits(), 0);
        assertEq(forge.totalRepresentedUnits(), 0);
        assertTrue(forge.primitiveInvariantHolds());
    }

    function testSlippageProtectedBuyAndSell() external {
        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(BerylBitsB20Curve.CostExceedsMaximum.selector, 0.0005 ether, 0.0004 ether)
        );
        curve.buy{value: 0.0005 ether}(1, 0.0004 ether);

        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1, 0.0005 ether);

        vm.startPrank(alice);
        token.approve(address(curve), 1 ether);
        vm.expectRevert(
            abi.encodeWithSelector(BerylBitsB20Curve.PayoutBelowMinimum.selector, 0.00046 ether, 0.0005 ether)
        );
        curve.sell(1, 0.0005 ether);
        curve.sell(1, 0.00046 ether);
        vm.stopPrank();

        assertEq(curve.marketOutstandingUnits(), 0);
    }

    function testB20LifecycleActionsEmitMemos() external {
        vm.recordLogs();
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        Vm.Log[] memory buyLogs = vm.getRecordedLogs();
        assertTrue(_hasMemo(buyLogs, address(token), address(curve), curve.MEMO_CURVE_BUY()));

        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        vm.recordLogs();
        uint256 commitmentId = forge.commitForge(1);
        Vm.Log[] memory commitLogs = vm.getRecordedLogs();
        vm.stopPrank();
        assertTrue(_hasForgeCommittedEvent(commitLogs, commitmentId, alice));

        vm.roll(block.number + 1);
        vm.recordLogs();
        forge.reveal(commitmentId);
        Vm.Log[] memory revealLogs = vm.getRecordedLogs();
        assertTrue(_hasMemo(revealLogs, address(token), address(forge), forge.MEMO_FORGE_REVEAL()));

        uint256[] memory ids = new uint256[](1);
        ids[0] = 1;
        vm.prank(alice);
        vm.recordLogs();
        forge.redeem(ids);
        Vm.Log[] memory redeemLogs = vm.getRecordedLogs();
        assertTrue(_hasMemo(redeemLogs, address(token), address(forge), forge.MEMO_REDEEM()));

        vm.startPrank(alice);
        token.approve(address(curve), 1 ether);
        vm.recordLogs();
        curve.sell(1);
        Vm.Log[] memory sellLogs = vm.getRecordedLogs();
        vm.stopPrank();
        assertTrue(_hasMemo(sellLogs, address(token), address(curve), curve.MEMO_CURVE_SELL()));
    }

    function testRedeemAndSellEmitsRedeemAndCurveSellMemos() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        _commitAndReveal(alice, 1);

        uint256[] memory ids = new uint256[](1);
        ids[0] = 1;
        vm.prank(alice);
        vm.recordLogs();
        forge.redeemAndSell(ids, 0.00046 ether);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        assertTrue(_hasMemo(logs, address(token), address(forge), forge.MEMO_REDEEM_AND_SELL()));
        assertTrue(_hasMemo(logs, address(token), address(curve), curve.MEMO_CURVE_SELL()));
    }

    function testRedeemAndSellBurnsNftAndPaysEth() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        _commitAndReveal(alice, 1);

        uint256[] memory ids = new uint256[](1);
        ids[0] = 1;
        uint256 beforeBalance = alice.balance;

        vm.prank(alice);
        forge.redeemAndSell(ids, 0.00046 ether);

        assertEq(alice.balance, beforeBalance + 0.00046 ether);
        assertEq(token.balanceOf(address(forge)), 0);
        assertEq(token.balanceOf(alice), 0);
        assertEq(nft.liveSupply(), 0);
        assertEq(curve.marketOutstandingUnits(), 0);
        vm.expectRevert(BerylBitsB20NFT.NonexistentToken.selector);
        nft.ownerOf(1);
    }

    function testRedeemAndSellProtectsMinPayoutAndOwnership() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        _commitAndReveal(alice, 1);

        uint256[] memory ids = new uint256[](1);
        ids[0] = 1;

        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(BerylBitsB20Curve.PayoutBelowMinimum.selector, 0.00046 ether, 0.0005 ether)
        );
        forge.redeemAndSell(ids, 0.0005 ether);

        vm.prank(bob);
        vm.expectRevert(BerylBitsB20NFT.NotTokenOwner.selector);
        forge.redeemAndSell(ids, 0);
    }

    function testCrystalArtIsTextFreeCenteredAndHasNoCharacterTraits() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        _commitAndReveal(alice, 1);

        string memory svg = nft.imageSVG(1);
        assertFalse(_contains(svg, "<text"));
        assertFalse(_contains(svg, "font-"));
        assertFalse(_contains(svg, "eye"));
        assertFalse(_contains(svg, "antenna"));
        assertFalse(_contains(svg, "aura"));
        assertTrue(_contains(svg, "<rect"));
        assertTrue(_contains(svg, "shape-rendering=\"crispEdges\""));
        assertTrue(_contains(svg, 'x="100"'));
        assertTrue(_contains(svg, 'x="200"'));
        assertTrue(_contains(svg, 'y="60"'));
        assertTrue(_contains(svg, 'y="240"'));

        string memory uri = nft.tokenURI(1);
        assertFalse(_contains(uri, "Eyes"));
        assertFalse(_contains(uri, "Aura"));
        assertFalse(_contains(uri, "Antenna"));
    }

    function testTraitSetRequiresLiveToken() external {
        vm.expectRevert(BerylBitsB20NFT.NonexistentToken.selector);
        nft.traitSet(1);

        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        _commitAndReveal(alice, 1);

        nft.traitSet(1);

        uint256[] memory ids = new uint256[](1);
        ids[0] = 1;
        vm.prank(alice);
        forge.redeem(ids);

        vm.expectRevert(BerylBitsB20NFT.NonexistentToken.selector);
        nft.traitSet(1);
    }

    function testEveryTraitDimensionChangesPreviewArt() external view {
        for (uint256 salt = 0; salt < 6; ++salt) {
            bytes32[6] memory hashes;
            for (uint256 valueIndex = 0; valueIndex < 6; ++valueIndex) {
                bytes32 seed = _seedForControlledTrait(salt, valueIndex);
                hashes[valueIndex] = keccak256(bytes(nft.previewSVG(seed, 250)));
            }

            for (uint256 i = 0; i < hashes.length; ++i) {
                for (uint256 j = i + 1; j < hashes.length; ++j) {
                    assertTrue(hashes[i] != hashes[j]);
                }
            }
        }
    }

    function testClassTraitHasDistinctFrame() external view {
        bytes32 seed = _seedForControlledTrait(0, 0);
        string memory founder = nft.previewSVG(seed, 1);
        string memory standard = nft.previewSVG(seed, 250);
        string memory signal = nft.previewSVG(seed, 501);

        // Founder Bit is a metadata-only tier now — no special border overlay (gold frame
        // removed), so its rendered SVG matches Standard Bit's default frame byte-for-byte.
        assertFalse(_contains(founder, "#ffd66e"));
        assertTrue(_contains(signal, "#64d8ff"));
        assertTrue(_contains(standard, 'stroke="#07112d"'));
        assertTrue(_contains(founder, 'stroke="#07112d"'));
        assertEq(keccak256(bytes(founder)), keccak256(bytes(standard)));
        assertTrue(keccak256(bytes(signal)) != keccak256(bytes(standard)));
        assertTrue(keccak256(bytes(founder)) != keccak256(bytes(signal)));
    }

    function testPreviewSvgGoldenMasterHashes() external view {
        bytes32 baseSeed = _seedForControlledTrait(0, 0);
        bytes32 royalSeed = _seedForControlledTrait(5, 5);

        // tokenId 1 (Founder Bit) now renders identically to Standard Bit's default frame —
        // the gold Founder border was removed, so this hash intentionally matches the one below.
        assertEq(
            keccak256(bytes(nft.previewSVG(baseSeed, 1))),
            0xef6d1d624c9d15580467a88ca7173e6cd8e49f593560f9b72a8ad94741ebb212
        );
        assertEq(
            keccak256(bytes(nft.previewSVG(baseSeed, 250))),
            0xef6d1d624c9d15580467a88ca7173e6cd8e49f593560f9b72a8ad94741ebb212
        );
        assertEq(
            keccak256(bytes(nft.previewSVG(baseSeed, 501))),
            0x05647252f797101f9f03d42ec19cb1749aa4d83c08dd368ae4165c4ece7fc082
        );
        assertEq(
            keccak256(bytes(nft.previewSVG(royalSeed, 703))),
            0x40e973fe955f9e3237213dc5eab29c02116ff1bd286e4f641fe05e70cc76452e
        );
    }

    function testTradingPauseOnlyBlocksCurveAndRedeemAndSell() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);

        vm.prank(treasury);
        curve.pauseTrading();
        assertTrue(curve.tradingPaused());

        vm.prank(alice);
        vm.expectRevert(BerylBitsB20Curve.TradingPaused.selector);
        curve.buy{value: 0.0005 ether}(1);

        _commitAndReveal(alice, 1);
        uint256[] memory ids = new uint256[](1);
        ids[0] = 1;

        vm.startPrank(alice);
        vm.expectRevert(BerylBitsB20Curve.TradingPaused.selector);
        forge.redeemAndSell(ids, 0);
        forge.redeem(ids);

        token.approve(address(curve), 1 ether);
        vm.expectRevert(BerylBitsB20Curve.TradingPaused.selector);
        curve.sell(1);
        vm.stopPrank();

        vm.prank(treasury);
        curve.unpauseTrading();
        assertFalse(curve.tradingPaused());
    }

    function testOnlyTreasuryCanPauseAndRescue() external {
        vm.prank(alice);
        vm.expectRevert(BerylBitsB20Curve.NotTreasury.selector);
        curve.pauseTrading();

        vm.prank(alice);
        vm.expectRevert(BerylBitsB20Curve.NotTreasury.selector);
        curve.unpauseTrading();

        vm.prank(alice);
        vm.expectRevert(BerylBitsB20Curve.NotTreasury.selector);
        curve.rescueExcessETH(payable(alice), 0);

        vm.prank(alice);
        vm.expectRevert(BerylBitsB20Curve.NotTreasury.selector);
        curve.rescueERC20(address(otherToken), alice, 0);
    }

    function testConstructorsRejectZeroAddresses() external {
        vm.expectRevert(BerylBitsB20Curve.ZeroAddress.selector);
        new BerylBitsB20Curve(address(0), treasury);

        vm.expectRevert(BerylBitsB20Curve.ZeroAddress.selector);
        new BerylBitsB20Curve(address(token), address(0));

        vm.expectRevert(BerylBitsB20Forge.ZeroAddress.selector);
        new BerylBitsB20Forge(address(0), address(nft), address(curve));

        vm.expectRevert(BerylBitsB20Forge.ZeroAddress.selector);
        new BerylBitsB20Forge(address(token), address(0), address(curve));

        vm.expectRevert(BerylBitsB20Forge.ZeroAddress.selector);
        new BerylBitsB20Forge(address(token), address(nft), address(0));
    }

    function testRescueProtectsCurveLiabilities() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        assertEq(curve.curveLiability(), 0.00046 ether);
        assertEq(curve.excessETH(), 0);

        vm.prank(treasury);
        vm.expectRevert(abi.encodeWithSelector(BerylBitsB20Curve.RescueWouldBreakLiabilities.selector, 1, 0));
        curve.rescueExcessETH(payable(admin), 1);

        vm.deal(address(curve), address(curve).balance + 1 ether);
        uint256 adminBefore = admin.balance;
        vm.prank(treasury);
        curve.rescueExcessETH(payable(admin), 1 ether);
        assertEq(admin.balance, adminBefore + 1 ether);
        assertEq(address(curve).balance, curve.curveLiability());
    }

    function testRescueERC20BlocksB20ButAllowsWrongToken() external {
        vm.prank(treasury);
        vm.expectRevert(BerylBitsB20Curve.CannotRescueB20.selector);
        curve.rescueERC20(address(token), admin, 1 ether);

        uint256 before = otherToken.balanceOf(admin);
        vm.prank(treasury);
        curve.rescueERC20(address(otherToken), admin, 1 ether);
        assertEq(otherToken.balanceOf(admin), before + 1 ether);
    }

    function testZeroAddressPayoutAndRescueTargetsAreRejected() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);

        vm.startPrank(alice);
        token.approve(address(curve), 1 ether);
        vm.expectRevert(BerylBitsB20Curve.ZeroAddress.selector);
        curve.sellTo(1, 0, address(0));
        vm.stopPrank();

        vm.prank(treasury);
        vm.expectRevert(BerylBitsB20Curve.ZeroAddress.selector);
        curve.rescueExcessETH(payable(address(0)), 0);

        vm.prank(treasury);
        vm.expectRevert(BerylBitsB20Curve.ZeroAddress.selector);
        curve.rescueERC20(address(otherToken), address(0), 0);
    }

    function testUnauthorizedBurnMintAndRedeemAreBlocked() external {
        vm.prank(alice);
        vm.expectRevert();
        token.mint(alice, 1 ether);

        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        _commitAndReveal(alice, 1);

        uint256[] memory ids = new uint256[](1);
        ids[0] = 1;
        vm.prank(bob);
        vm.expectRevert(BerylBitsB20NFT.NotTokenOwner.selector);
        forge.redeem(ids);
    }

    function testPublicCapAndTotalCapAreEnforced() external {
        vm.expectRevert(BerylBitsB20Curve.PublicCapExceeded.selector);
        curve.quoteBuy(10_001);

        vm.startPrank(address(forge));
        vm.expectRevert(BerylBitsB20NFT.SupplyExceeded.selector);
        nft.mintFromForge(alice, 10_001, bytes32(0));
        vm.stopPrank();
    }

    function testNftCapUsesLiveSupplyNotLifetimeMints() external {
        vm.startPrank(address(forge));
        nft.mintFromForge(alice, 10_000, bytes32(uint256(1)));
        nft.burnFromForge(alice, 1);
        nft.mintFromForge(alice, 1, bytes32(uint256(2)));
        vm.stopPrank();

        assertEq(nft.totalMinted(), 10_001);
        assertEq(nft.liveSupply(), 10_000);
        assertEq(nft.ownerOf(10_001), alice);
    }

    function testBindForgeIsOneTimeAndDeployerOnly() external {
        BerylBitsB20NFT freshNft = new BerylBitsB20NFT();

        vm.prank(alice);
        vm.expectRevert(BerylBitsB20NFT.NotDeployer.selector);
        freshNft.bindForge(address(forge));

        vm.expectRevert(BerylBitsB20NFT.ZeroAddress.selector);
        freshNft.bindForge(address(0));

        freshNft.bindForge(address(forge));
        assertEq(freshNft.forge(), address(forge));

        vm.expectRevert(BerylBitsB20NFT.ForgeAlreadyBound.selector);
        freshNft.bindForge(address(0xF00));
    }

    function testOnlyForgeCanMintAndBurnNft() external {
        vm.prank(alice);
        vm.expectRevert(BerylBitsB20NFT.NotForge.selector);
        nft.mintFromForge(alice, 1, bytes32(0));

        vm.prank(address(forge));
        nft.mintFromForge(alice, 1, bytes32(uint256(0xdead)));

        vm.prank(alice);
        vm.expectRevert(BerylBitsB20NFT.NotForge.selector);
        nft.burnFromForge(alice, 1);
    }

    function testReentrantSellerCannotDrainCurve() external {
        ReentrantSellerImmutable attacker = new ReentrantSellerImmutable(curve, token);
        vm.deal(address(attacker), 1 ether);

        attacker.buyOne{value: 0.0005 ether}();
        uint256 attackerBefore = address(attacker).balance;
        attacker.sellOne();

        assertEq(token.balanceOf(address(attacker)), 0);
        assertEq(curve.marketOutstandingUnits(), 0);
        assertEq(address(attacker).balance, attackerBefore + 0.00046 ether);
    }

    function testReentrantForgeReceiverCannotCreateExtraValue() external {
        ReentrantForgeReceiverImmutable receiver = new ReentrantForgeReceiverImmutable(curve, forge, token);
        vm.deal(address(receiver), 1 ether);

        receiver.buyAndCommit{value: 0.0005 ether}();
        vm.roll(block.number + 1);

        vm.expectRevert(BerylBitsB20NFT.InvalidReceiver.selector);
        receiver.revealNow();

        assertEq(nft.balanceOf(address(receiver)), 0);
        assertEq(curve.marketOutstandingUnits(), 1);
        // Escrow held by forge on behalf of the still-open commitment.
        assertEq(token.balanceOf(address(forge)), 1 ether);
        assertEq(forge.totalCommittedUnits(), 1);
    }

    // ---------- commit-reveal specific ----------

    function testCommitEscrowsB20AndTracksState() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);

        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        uint256 commitmentId = forge.commitForge(1);
        vm.stopPrank();

        assertEq(commitmentId, 1);
        assertEq(forge.nextCommitmentId(), 1);
        assertEq(forge.totalCommittedUnits(), 1);
        assertEq(token.balanceOf(alice), 0);
        assertEq(token.balanceOf(address(forge)), 1 ether);

        (address user, uint96 quantity, uint256 commitBlock, bool settled) = forge.commitments(commitmentId);
        assertEq(user, alice);
        assertEq(uint256(quantity), 1);
        assertEq(commitBlock, block.number);
        assertFalse(settled);
    }

    function testRevealTooEarlyReverts() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);

        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        uint256 commitmentId = forge.commitForge(1);
        vm.expectRevert(BerylBitsB20Forge.RevealTooEarly.selector);
        forge.reveal(commitmentId);
        vm.stopPrank();
    }

    function testRevealCanBeCalledByAnyone() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);

        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        uint256 commitmentId = forge.commitForge(1);
        vm.stopPrank();

        vm.roll(block.number + 1);

        vm.prank(bob);
        uint256 firstTokenId = forge.reveal(commitmentId);
        assertEq(firstTokenId, 1);
        assertEq(nft.ownerOf(1), alice);
    }

    function testDoubleRevealReverts() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        (uint256 commitmentId,) = _commitAndReveal(alice, 1);

        vm.expectRevert(BerylBitsB20Forge.CommitmentAlreadySettled.selector);
        forge.reveal(commitmentId);
    }

    function testRevealWindowExpiredForcesReclaim() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);

        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        uint256 commitmentId = forge.commitForge(1);
        vm.stopPrank();

        // Advance past the 256-block window; blockhash(commitBlock) becomes 0.
        vm.roll(block.number + 257);

        vm.expectRevert(BerylBitsB20Forge.RevealWindowExpired.selector);
        forge.reveal(commitmentId);

        vm.prank(alice);
        forge.reclaim(commitmentId);

        assertEq(token.balanceOf(alice), 1 ether);
        assertEq(token.balanceOf(address(forge)), 0);
        assertEq(forge.totalCommittedUnits(), 0);

        vm.prank(alice);
        vm.expectRevert(BerylBitsB20Forge.CommitmentAlreadySettled.selector);
        forge.reclaim(commitmentId);
    }

    function testReclaimBeforeWindowExpiresReverts() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);

        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        uint256 commitmentId = forge.commitForge(1);
        vm.stopPrank();

        // Same block: reclaim rejected because commitBlock hash is not yet reachable.
        vm.prank(alice);
        vm.expectRevert(BerylBitsB20Forge.ReclaimNotYetAvailable.selector);
        forge.reclaim(commitmentId);

        // One block later: hash still available, so reveal path is still open — reclaim rejected.
        vm.roll(block.number + 1);
        vm.prank(alice);
        vm.expectRevert(BerylBitsB20Forge.ReclaimNotYetAvailable.selector);
        forge.reclaim(commitmentId);
    }

    function testReclaimIsOwnerOnly() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);

        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        uint256 commitmentId = forge.commitForge(1);
        vm.stopPrank();

        vm.roll(block.number + 257);

        vm.prank(bob);
        vm.expectRevert(BerylBitsB20Forge.CommitmentNotOwner.selector);
        forge.reclaim(commitmentId);
    }

    function testCommitmentSupplyCapCountsPendingUnits() external {
        vm.deal(alice, 100 ether);
        vm.startPrank(alice);
        curve.buy{value: 20 ether}(10_000, type(uint256).max);
        token.approve(address(forge), 10_000 ether);
        // Fill the entire 10,000 supply cap using max-sized commits (100 each), all left
        // unrevealed, to prove totalCommittedUnits alone — not just live NFTs — blocks new commits.
        uint256 maxCommit = forge.MAX_COMMIT_QUANTITY();
        for (uint256 i = 0; i < 10_000 / maxCommit; ++i) {
            forge.commitForge(maxCommit);
        }
        assertEq(forge.totalCommittedUnits(), 10_000);
        vm.expectRevert(BerylBitsB20Forge.SupplyExceeded.selector);
        forge.commitForge(1);
        vm.stopPrank();
    }

    function testCommitRejectsZeroQuantity() external {
        vm.prank(alice);
        vm.expectRevert(BerylBitsB20Forge.AmountZero.selector);
        forge.commitForge(0);
    }

    function testCommitRejectsQuantityAboveMaxCommitLimit() external {
        uint256 tooMany = forge.MAX_COMMIT_QUANTITY() + 1;
        vm.deal(alice, 100 ether);
        vm.startPrank(alice);
        curve.buy{value: 10 ether}(tooMany, type(uint256).max);
        token.approve(address(forge), tooMany * 1 ether);
        vm.expectRevert(
            abi.encodeWithSelector(
                BerylBitsB20Forge.QuantityExceedsCommitLimit.selector, tooMany, forge.MAX_COMMIT_QUANTITY()
            )
        );
        forge.commitForge(tooMany);
        vm.stopPrank();
    }

    function testRevealGasStaysBoundedAtMaxCommitQuantity() external {
        uint256 maxCommit = forge.MAX_COMMIT_QUANTITY();
        vm.deal(alice, 100 ether);
        vm.startPrank(alice);
        curve.buy{value: 10 ether}(maxCommit, type(uint256).max);
        token.approve(address(forge), maxCommit * 1 ether);
        uint256 commitmentId = forge.commitForge(maxCommit);
        vm.stopPrank();

        vm.roll(block.number + 1);
        uint256 gasBefore = gasleft();
        forge.reveal(commitmentId);
        uint256 gasUsed = gasBefore - gasleft();

        // Comfortably under any realistic L2 block gas limit even at the hard per-commit cap.
        assertLt(gasUsed, 10_000_000);
        assertEq(nft.liveSupply(), maxCommit);
    }

    function testCommitmentSeedIsBoundToCommitBlockHash() external {
        vm.prank(alice);
        curve.buy{value: 0.005 ether}(2, type(uint256).max);

        vm.prank(alice);
        token.approve(address(forge), 2 ether);

        uint256 startBlock = block.number;

        vm.prank(alice);
        uint256 c1 = forge.commitForge(1);
        vm.roll(startBlock + 1);
        forge.reveal(c1);
        bytes32 seedA = nft.tokenSeed(1);

        vm.prank(alice);
        uint256 c2 = forge.commitForge(1);
        vm.roll(startBlock + 3);
        forge.reveal(c2);
        bytes32 seedB = nft.tokenSeed(2);

        assertTrue(seedA != seedB);
    }

    function testNoPerWalletBuyCap() external {
        vm.startPrank(alice);
        curve.buy{value: 10 ether}(20, type(uint256).max);
        curve.buy{value: 10 ether}(30, type(uint256).max);
        vm.stopPrank();

        assertEq(token.balanceOf(alice), 50 ether);
        assertEq(curve.marketOutstandingUnits(), 50);
    }

    // ---------- helpers ----------

    function _contains(string memory haystack, string memory needle) internal pure returns (bool) {
        bytes memory h = bytes(haystack);
        bytes memory n = bytes(needle);
        if (n.length == 0 || n.length > h.length) return false;

        for (uint256 i = 0; i <= h.length - n.length; ++i) {
            bool matched = true;
            for (uint256 j = 0; j < n.length; ++j) {
                if (h[i + j] != n[j]) {
                    matched = false;
                    break;
                }
            }
            if (matched) return true;
        }

        return false;
    }

    function _hasMemo(Vm.Log[] memory logs, address emitter, address caller, bytes32 memo)
        internal
        pure
        returns (bool)
    {
        bytes32 callerTopic = bytes32(uint256(uint160(caller)));
        for (uint256 i = 0; i < logs.length; ++i) {
            if (logs[i].emitter != emitter || logs[i].topics.length != 3) continue;
            if (logs[i].topics[0] == MEMO_TOPIC && logs[i].topics[1] == callerTopic && logs[i].topics[2] == memo) {
                return true;
            }
        }
        return false;
    }

    function _hasForgeCommittedEvent(Vm.Log[] memory logs, uint256 commitmentId, address user)
        internal
        pure
        returns (bool)
    {
        bytes32 topic0 = keccak256("ForgeCommitted(uint256,address,uint256,uint256)");
        for (uint256 i = 0; i < logs.length; ++i) {
            if (logs[i].topics.length < 3) continue;
            if (logs[i].topics[0] != topic0) continue;
            if (uint256(logs[i].topics[1]) != commitmentId) continue;
            if (address(uint160(uint256(logs[i].topics[2]))) != user) continue;
            return true;
        }
        return false;
    }

    function _seedForControlledTrait(uint256 targetSalt, uint256 targetIndex) internal pure returns (bytes32) {
        if (targetSalt == 0) {
            if (targetIndex == 0) return 0x4312a1fd36c10c52c539cc99f42a248f385f6f3e5269400f5acce9ea1a3c0759;
            if (targetIndex == 1) return 0x704b30b7607edd9008f9fc3d74327e603e2eba30affcc1c43198ca268987b30f;
            if (targetIndex == 2) return 0xd5ed4078bfdd507bf8f4f609b031d6cc283ee4728de84b4710924e5b4cd4929a;
            if (targetIndex == 3) return 0x805cbccb88c7ef35179430c1adb4e5eca024fe5b1a64ae22f676e514cfc76583;
            if (targetIndex == 4) return 0x3cf3ee9e38d2b55a923596e0c907579318cf2f4444c3b3ff8e01c0217df5d18d;
            if (targetIndex == 5) return 0x014ccad0f98f7325cda23acbde6e5c35e3ca879ec5f3c91a10019cb4115fcd65;
        }
        if (targetSalt == 1) {
            if (targetIndex == 0) return 0xe2eaff8c2999defa340ecd8cacd1f1f849580f3ddb363c25def680b52fcb7a42;
            if (targetIndex == 1) return 0x821d89f9e36fb7fa57a1a6450581ea3e211d95bc3ec8b3e6a0c013e4ab7ce234;
            if (targetIndex == 2) return 0x664913df274bc0d957077aba3cbcc8867f32d9c8e1b7850b8ce88f76d72140f8;
            if (targetIndex == 3) return 0x25ea9e33064deba4dfd256ad50e7c90acb867fb81c7dbeb672e3c2ddb880357f;
            if (targetIndex == 4) return 0x78472be73f9b1993b36efae794851097b3d3f20895267857c25b8567857d65a2;
            if (targetIndex == 5) return 0x6664171463fdd0c3db07d2e7d3a146ba8d44f862a6da0cfd3fa31c7c37e69de9;
        }
        if (targetSalt == 2) {
            if (targetIndex == 0) return 0xf5f9fdc15e111071ab9b61e45279ff20caf446e71578e78c09fa5fe56ac79e26;
            if (targetIndex == 1) return 0x9837ccb95fce8fe518a14795a0336673e833390d9005b57c04f7092d09318257;
            if (targetIndex == 2) return 0x1245319fb91462ed3f954849bd276e4614a07558fee524e3da3487c98c4820ed;
            if (targetIndex == 3) return 0x631f127e16d87f2a250402df2a3f7b64f38b3243f04738a2e8e17c3a6a84bff1;
            if (targetIndex == 4) return 0x71cb3722ae254eec444053157ea7f8f590bebadaf5b136f130d0f3e15e618495;
            if (targetIndex == 5) return 0xe29c08c9b900e309d0bf942d81a31feef00462346a16b282eabf6e19e473f09e;
        }
        if (targetSalt == 3) {
            if (targetIndex == 0) return 0x80f5d3fcde3d83c933fd03bfd3a0a70dd5e3689bd8fb490f3f920f358db22ee8;
            if (targetIndex == 1) return 0xb8954a1cf16c4aa9977caa232a695aa9e99867f3138cbd0c3f25c155d9190aca;
            if (targetIndex == 2) return 0x3fd0740cd84b4840d2e9550ea60971182be6cd4b0019a8de4335a0f85e9581ec;
            if (targetIndex == 3) return 0x16a4748807cf5dca130b71b9b0524d837155f6adf9ab54e396cb1a0a29a7640f;
            if (targetIndex == 4) return 0x213ad4976295d937f658a6603584f86bee4418a6a7200bc7709dff0d6f0eb19b;
            if (targetIndex == 5) return 0x94268f2a91676dbf0d301f21a28ee1988daf56220535af0b0217a053da83a001;
        }
        if (targetSalt == 4) {
            if (targetIndex == 0) return 0x2f6bdee656f22b87d5e713e0abf831dd66851667cff77338b05c0ab00f2c0289;
            if (targetIndex == 1) return 0x55a054f331317bbaf602bc9bdead8dec952e589be9bc4db2cdca9e3f6a002d82;
            if (targetIndex == 2) return 0xb4648e640a00eed2119c60a9625e5dab5545acc092be1a112404760997e55b93;
            if (targetIndex == 3) return 0x9cb5914986da426fd3656fd9d83a6b737e6b4e6e570b7b0ba119b913d277f518;
            if (targetIndex == 4) return 0x7f51af724c72e0b2db744ebfece3f16cc24d76ad7ac30c09c5729d5af31c564e;
            if (targetIndex == 5) return 0xaf2964db0f24370735cd0669af1fc80b83cbb295001b19270ae9bd8611d66fe6;
        }
        if (targetSalt == 5) {
            if (targetIndex == 0) return 0xbeecad58283264226308faa39184a2dae4aa59434944bd78e3cb16910cf5da27;
            if (targetIndex == 1) return 0xe2b702a9567a72fa7613157c0b6ed2633be2df613cefba05e9e7436c066a799e;
            if (targetIndex == 2) return 0x7bf106b02549ac68245e1dce30b850fb1d31d27e7b7b6fe0240f1db129c4c61c;
            if (targetIndex == 3) return 0x0f2ae2891287e2d36a4cfb70280690da52c9f6c52e200fc0d71e8b628a5296b4;
            if (targetIndex == 4) return 0xc9052703debd68720a8a976bf02ad108320883aca6cbab4b166c8181ab4a6542;
            if (targetIndex == 5) return 0x1e07190b981a8fb023241dd209977c30b2767881d37673aab1758d11d83dbc60;
        }
        revert("seed not found");
    }
}

contract ReentrantSellerImmutable {
    BerylBitsB20Curve internal immutable curve;
    BerylBitsB20Token internal immutable token;
    bool internal reentered;

    constructor(BerylBitsB20Curve curve_, BerylBitsB20Token token_) {
        curve = curve_;
        token = token_;
    }

    function buyOne() external payable {
        curve.buy{value: msg.value}(1);
    }

    function sellOne() external {
        token.approve(address(curve), 1 ether);
        curve.sell(1);
    }

    receive() external payable {
        if (!reentered) {
            reentered = true;
            try curve.sell(1) {} catch {}
        }
    }
}

contract ReentrantForgeReceiverImmutable is IERC721Receiver {
    BerylBitsB20Curve internal immutable curve;
    BerylBitsB20Forge internal immutable forge;
    BerylBitsB20Token internal immutable token;
    uint256 public pendingCommitment;

    constructor(BerylBitsB20Curve curve_, BerylBitsB20Forge forge_, BerylBitsB20Token token_) {
        curve = curve_;
        forge = forge_;
        token = token_;
    }

    function buyAndCommit() external payable {
        curve.buy{value: msg.value}(1);
        token.approve(address(forge), 1 ether);
        pendingCommitment = forge.commitForge(1);
    }

    function revealNow() external {
        forge.reveal(pendingCommitment);
    }

    function onERC721Received(address, address, uint256 tokenId, bytes calldata) external returns (bytes4) {
        uint256[] memory ids = new uint256[](1);
        ids[0] = tokenId;
        forge.redeem(ids);
        return this.onERC721Received.selector;
    }
}
