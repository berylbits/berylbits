// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {BerylBitsB20Token} from "../src/BerylBitsB20Token.sol";
import {BerylBitsB20CurveUpgradeable} from "../src/BerylBitsB20CurveUpgradeable.sol";
import {BerylBitsB20ForgeUpgradeable} from "../src/BerylBitsB20ForgeUpgradeable.sol";
import {BerylBitsB20NFTUpgradeable} from "../src/BerylBitsB20NFTUpgradeable.sol";
import {BerylBitsUpgradeableBase} from "../src/BerylBitsUpgradeableBase.sol";

contract BerylBitsUpgradeableFlowTest is Test {
    BerylBitsB20Token internal token;
    BerylBitsB20Token internal otherToken;
    BerylBitsB20CurveUpgradeable internal curve;
    BerylBitsB20ForgeUpgradeable internal forge;
    BerylBitsB20NFTUpgradeable internal nft;

    address internal admin = address(0xA11CE);
    address internal treasury = address(0xBEEF);
    address internal multisig = address(0x5151);
    address internal timelock = address(0x710C);
    address internal alice = address(0xCAFE);
    address internal bob = address(0xB0B);

    function setUp() external {
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
        vm.deal(admin, 100 ether);

        token = new BerylBitsB20Token(admin);
        otherToken = new BerylBitsB20Token(admin);

        BerylBitsB20NFTUpgradeable nftImplementation = new BerylBitsB20NFTUpgradeable();
        nft = BerylBitsB20NFTUpgradeable(
            address(
                new ERC1967Proxy(
                    address(nftImplementation), abi.encodeCall(BerylBitsB20NFTUpgradeable.initialize, (admin))
                )
            )
        );

        BerylBitsB20ForgeUpgradeable forgeImplementation = new BerylBitsB20ForgeUpgradeable();
        forge = BerylBitsB20ForgeUpgradeable(
            address(
                new ERC1967Proxy(
                    address(forgeImplementation),
                    abi.encodeCall(BerylBitsB20ForgeUpgradeable.initialize, (address(token), address(nft), admin))
                )
            )
        );

        BerylBitsB20CurveUpgradeable curveImplementation = new BerylBitsB20CurveUpgradeable();
        curve = BerylBitsB20CurveUpgradeable(
            payable(address(
                    new ERC1967Proxy(
                        address(curveImplementation),
                        abi.encodeCall(BerylBitsB20CurveUpgradeable.initialize, (address(token), admin, treasury))
                    )
                ))
        );

        vm.startPrank(admin);
        token.grantRole(token.MINT_ROLE(), address(curve));
        token.grantRole(token.BURN_ROLE(), address(curve));
        token.grantRole(token.MINT_ROLE(), address(forge));
        token.grantRole(token.BURN_ROLE(), address(forge));
        nft.grantRole(nft.FORGE_ROLE(), address(forge));
        forge.initializeV2(address(curve));
        otherToken.grantRole(otherToken.MINT_ROLE(), admin);
        otherToken.mint(address(curve), 10 ether);
        curve.grantRole(curve.PAUSE_ROLE(), multisig);
        curve.grantRole(curve.RESCUE_ROLE(), multisig);
        curve.grantRole(curve.UPGRADER_ROLE(), timelock);
        curve.revokeRole(curve.UPGRADER_ROLE(), admin);
        vm.stopPrank();
    }

    function testUpgradeableFullRoundTripAndBurns() external {
        assertEq(token.balanceOf(admin), 0);
        assertEq(token.totalSupply(), 0);

        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);

        assertEq(token.balanceOf(alice), 1 ether);
        assertEq(token.totalSupply(), 1 ether);
        assertEq(curve.marketOutstandingUnits(), 1);
        assertEq(treasury.balance, 0.00004 ether);
        assertEq(address(curve).balance, 0.00046 ether);

        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        forge.forge(1);
        vm.stopPrank();

        assertEq(token.balanceOf(alice), 0);
        assertEq(token.totalSupply(), 0);
        assertEq(nft.ownerOf(1), alice);
        assertEq(nft.liveSupply(), 1);
        assertEq(curve.marketOutstandingUnits(), 1);

        uint256[] memory ids = new uint256[](1);
        ids[0] = 1;
        vm.prank(alice);
        forge.redeem(ids);

        assertEq(token.balanceOf(alice), 1 ether);
        assertEq(token.totalSupply(), 1 ether);
        assertEq(nft.liveSupply(), 0);
        vm.expectRevert(BerylBitsB20NFTUpgradeable.NonexistentToken.selector);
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
    }

    function testSlippageProtectedBuyAndSell() external {
        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(BerylBitsB20CurveUpgradeable.CostExceedsMaximum.selector, 0.0005 ether, 0.0004 ether)
        );
        curve.buy{value: 0.0005 ether}(1, 0.0004 ether);

        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1, 0.0005 ether);

        vm.startPrank(alice);
        token.approve(address(curve), 1 ether);
        vm.expectRevert(
            abi.encodeWithSelector(
                BerylBitsB20CurveUpgradeable.PayoutBelowMinimum.selector, 0.00046 ether, 0.0005 ether
            )
        );
        curve.sell(1, 0.0005 ether);
        curve.sell(1, 0.00046 ether);
        vm.stopPrank();

        assertEq(curve.marketOutstandingUnits(), 0);
    }

    function testRedeemAndSellBurnsNftAndPaysEth() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        forge.forge(1);
        vm.stopPrank();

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
        vm.expectRevert(BerylBitsB20NFTUpgradeable.NonexistentToken.selector);
        nft.ownerOf(1);
    }

    function testRedeemAndSellProtectsMinPayoutAndOwnership() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        forge.forge(1);
        vm.stopPrank();

        uint256[] memory ids = new uint256[](1);
        ids[0] = 1;

        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(
                BerylBitsB20CurveUpgradeable.PayoutBelowMinimum.selector, 0.00046 ether, 0.0005 ether
            )
        );
        forge.redeemAndSell(ids, 0.0005 ether);

        vm.prank(bob);
        vm.expectRevert(BerylBitsB20NFTUpgradeable.NotTokenOwner.selector);
        forge.redeemAndSell(ids, 0);
    }

    function testCrystalArtIsTextFreeCenteredAndHasNoCharacterTraits() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        forge.forge(1);
        vm.stopPrank();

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
        vm.expectRevert(BerylBitsB20NFTUpgradeable.NonexistentToken.selector);
        nft.traitSet(1);

        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        forge.forge(1);
        vm.stopPrank();

        nft.traitSet(1);

        uint256[] memory ids = new uint256[](1);
        ids[0] = 1;
        vm.prank(alice);
        forge.redeem(ids);

        vm.expectRevert(BerylBitsB20NFTUpgradeable.NonexistentToken.selector);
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

        assertTrue(_contains(founder, "#ffd66e"));
        assertTrue(_contains(signal, "#64d8ff"));
        assertTrue(_contains(standard, 'stroke="#07112d"'));
        assertTrue(keccak256(bytes(founder)) != keccak256(bytes(standard)));
        assertTrue(keccak256(bytes(signal)) != keccak256(bytes(standard)));
        assertTrue(keccak256(bytes(founder)) != keccak256(bytes(signal)));
    }

    function testPauseBlocksCurveForgeAndNftTransfers() external {
        vm.prank(admin);
        curve.pause();
        vm.prank(alice);
        vm.expectRevert(BerylBitsUpgradeableBase.Paused.selector);
        curve.buy{value: 0.0005 ether}(1);

        vm.prank(admin);
        curve.unpause();
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);

        vm.prank(admin);
        forge.pause();
        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        vm.expectRevert(BerylBitsUpgradeableBase.Paused.selector);
        forge.forge(1);
        vm.stopPrank();

        vm.prank(admin);
        forge.unpause();
        vm.startPrank(alice);
        forge.forge(1);
        vm.stopPrank();

        vm.prank(admin);
        nft.pause();
        vm.prank(alice);
        vm.expectRevert(BerylBitsUpgradeableBase.Paused.selector);
        nft.transferFrom(alice, bob, 1);
    }

    function testOnlyUpgraderCanUpgrade() external {
        BerylBitsB20CurveUpgradeable newImplementation = new BerylBitsB20CurveUpgradeable();
        bytes32 upgraderRole = curve.UPGRADER_ROLE();

        vm.expectRevert(abi.encodeWithSelector(BerylBitsUpgradeableBase.AccessDenied.selector, upgraderRole, alice));
        vm.prank(alice);
        curve.upgradeToAndCall(address(newImplementation), "");

        vm.expectRevert(abi.encodeWithSelector(BerylBitsUpgradeableBase.AccessDenied.selector, upgraderRole, admin));
        vm.prank(admin);
        curve.upgradeToAndCall(address(newImplementation), "");

        vm.prank(timelock);
        curve.upgradeToAndCall(address(newImplementation), "");
        assertEq(address(curve.token()), address(token));
    }

    function testMultisigCanPauseButCannotUpgrade() external {
        vm.prank(multisig);
        curve.pause();
        assertTrue(curve.paused());

        BerylBitsB20CurveUpgradeable newImplementation = new BerylBitsB20CurveUpgradeable();
        vm.expectRevert(
            abi.encodeWithSelector(BerylBitsUpgradeableBase.AccessDenied.selector, curve.UPGRADER_ROLE(), multisig)
        );
        vm.prank(multisig);
        curve.upgradeToAndCall(address(newImplementation), "");
    }

    function testOnlyAdminCanGrantRoles() external {
        bytes32 adminRole = nft.DEFAULT_ADMIN_ROLE();
        bytes32 pauseRole = nft.PAUSE_ROLE();
        vm.expectRevert(abi.encodeWithSelector(BerylBitsUpgradeableBase.AccessDenied.selector, adminRole, alice));
        vm.prank(alice);
        nft.grantRole(pauseRole, alice);
    }

    function testInitializersRejectZeroAddresses() external {
        BerylBitsB20CurveUpgradeable curveImplementation = new BerylBitsB20CurveUpgradeable();
        vm.expectRevert(BerylBitsB20CurveUpgradeable.ZeroAddress.selector);
        new ERC1967Proxy(
            address(curveImplementation),
            abi.encodeCall(BerylBitsB20CurveUpgradeable.initialize, (address(0), admin, treasury))
        );

        BerylBitsB20ForgeUpgradeable forgeImplementation = new BerylBitsB20ForgeUpgradeable();
        vm.expectRevert(BerylBitsB20ForgeUpgradeable.ZeroAddress.selector);
        new ERC1967Proxy(
            address(forgeImplementation),
            abi.encodeCall(BerylBitsB20ForgeUpgradeable.initialize, (address(token), address(0), admin))
        );

        BerylBitsB20NFTUpgradeable nftImplementation = new BerylBitsB20NFTUpgradeable();
        vm.expectRevert(BerylBitsB20NFTUpgradeable.ZeroAddress.selector);
        new ERC1967Proxy(
            address(nftImplementation), abi.encodeCall(BerylBitsB20NFTUpgradeable.initialize, (address(0)))
        );
    }

    function testRescueProtectsCurveLiabilities() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        assertEq(curve.curveLiability(), 0.00046 ether);
        assertEq(curve.excessETH(), 0);

        vm.prank(admin);
        vm.expectRevert(abi.encodeWithSelector(BerylBitsB20CurveUpgradeable.RescueWouldBreakLiabilities.selector, 1, 0));
        curve.rescueExcessETH(payable(admin), 1);

        vm.deal(address(curve), address(curve).balance + 1 ether);
        uint256 adminBefore = admin.balance;
        vm.prank(admin);
        curve.rescueExcessETH(payable(admin), 1 ether);
        assertEq(admin.balance, adminBefore + 1 ether);
        assertEq(address(curve).balance, curve.curveLiability());
    }

    function testRescueERC20BlocksB20ButAllowsWrongToken() external {
        vm.prank(admin);
        vm.expectRevert(BerylBitsB20CurveUpgradeable.CannotRescueB20.selector);
        curve.rescueERC20(address(token), admin, 1 ether);

        uint256 before = otherToken.balanceOf(admin);
        vm.prank(admin);
        curve.rescueERC20(address(otherToken), admin, 1 ether);
        assertEq(otherToken.balanceOf(admin), before + 1 ether);
    }

    function testZeroAddressPayoutAndRescueTargetsAreRejected() external {
        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);

        vm.startPrank(alice);
        token.approve(address(curve), 1 ether);
        vm.expectRevert(BerylBitsB20CurveUpgradeable.ZeroAddress.selector);
        curve.sellTo(1, 0, address(0));
        vm.stopPrank();

        vm.prank(admin);
        vm.expectRevert(BerylBitsB20CurveUpgradeable.ZeroAddress.selector);
        curve.rescueExcessETH(payable(address(0)), 0);

        vm.prank(admin);
        vm.expectRevert(BerylBitsB20CurveUpgradeable.ZeroAddress.selector);
        curve.rescueERC20(address(otherToken), address(0), 0);
    }

    function testUnauthorizedBurnMintAndRedeemAreBlocked() external {
        vm.prank(alice);
        vm.expectRevert();
        token.mint(alice, 1 ether);

        vm.prank(alice);
        curve.buy{value: 0.0005 ether}(1);
        vm.startPrank(alice);
        token.approve(address(forge), 1 ether);
        forge.forge(1);
        vm.stopPrank();

        uint256[] memory ids = new uint256[](1);
        ids[0] = 1;
        vm.prank(bob);
        vm.expectRevert(BerylBitsB20NFTUpgradeable.NotTokenOwner.selector);
        forge.redeem(ids);
    }

    function testPublicCapAndTotalCapAreEnforced() external {
        vm.expectRevert(BerylBitsB20CurveUpgradeable.PublicCapExceeded.selector);
        curve.quoteBuy(10_001);

        vm.startPrank(address(forge));
        vm.expectRevert(BerylBitsB20NFTUpgradeable.SupplyExceeded.selector);
        nft.mintFromForge(alice, 10_001);
        vm.stopPrank();
    }

    function testNftCapUsesLiveSupplyNotLifetimeMints() external {
        vm.startPrank(address(forge));
        nft.mintFromForge(alice, 10_000);
        nft.burnFromForge(alice, 1);
        nft.mintFromForge(alice, 1);
        vm.stopPrank();

        assertEq(nft.totalMinted(), 10_001);
        assertEq(nft.liveSupply(), 10_000);
        assertEq(nft.ownerOf(10_001), alice);
    }

    function testInitializeV2IsAdminOnly() external {
        BerylBitsB20ForgeUpgradeable forgeImplementation = new BerylBitsB20ForgeUpgradeable();
        BerylBitsB20ForgeUpgradeable freshForge = BerylBitsB20ForgeUpgradeable(
            address(
                new ERC1967Proxy(
                    address(forgeImplementation),
                    abi.encodeCall(BerylBitsB20ForgeUpgradeable.initialize, (address(token), address(nft), admin))
                )
            )
        );

        vm.expectRevert(
            abi.encodeWithSelector(
                BerylBitsUpgradeableBase.AccessDenied.selector, freshForge.DEFAULT_ADMIN_ROLE(), alice
            )
        );
        vm.prank(alice);
        freshForge.initializeV2(address(curve));

        vm.prank(admin);
        freshForge.initializeV2(address(curve));
        assertEq(address(freshForge.curve()), address(curve));
    }

    function testReentrantSellerCannotDrainCurve() external {
        ReentrantSellerUpgradeable attacker = new ReentrantSellerUpgradeable(curve, token);
        vm.deal(address(attacker), 1 ether);

        attacker.buyOne{value: 0.0005 ether}();
        uint256 attackerBefore = address(attacker).balance;
        attacker.sellOne();

        assertEq(token.balanceOf(address(attacker)), 0);
        assertEq(curve.marketOutstandingUnits(), 0);
        assertEq(address(attacker).balance, attackerBefore + 0.00046 ether);
    }

    function testReentrantForgeReceiverCannotCreateExtraValue() external {
        ReentrantForgeReceiverUpgradeable receiver = new ReentrantForgeReceiverUpgradeable(curve, forge, token);
        vm.deal(address(receiver), 1 ether);

        vm.expectRevert(BerylBitsB20NFTUpgradeable.InvalidReceiver.selector);
        receiver.buyApproveAndForge{value: 0.0005 ether}();

        assertEq(token.balanceOf(address(receiver)), 0);
        assertEq(nft.balanceOf(address(receiver)), 0);
        assertEq(token.totalSupply(), 0);
        assertEq(curve.marketOutstandingUnits(), 0);
    }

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

    function testNoPerWalletBuyCap() external {
        vm.startPrank(alice);
        curve.buy{value: 10 ether}(20, type(uint256).max);
        curve.buy{value: 10 ether}(30, type(uint256).max);
        vm.stopPrank();

        assertEq(token.balanceOf(alice), 50 ether);
        assertEq(curve.marketOutstandingUnits(), 50);
    }
}

contract ReentrantSellerUpgradeable {
    BerylBitsB20CurveUpgradeable internal immutable curve;
    BerylBitsB20Token internal immutable token;
    bool internal reentered;

    constructor(BerylBitsB20CurveUpgradeable curve_, BerylBitsB20Token token_) {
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

contract ReentrantForgeReceiverUpgradeable is IERC721Receiver {
    BerylBitsB20CurveUpgradeable internal immutable curve;
    BerylBitsB20ForgeUpgradeable internal immutable forge;
    BerylBitsB20Token internal immutable token;

    constructor(BerylBitsB20CurveUpgradeable curve_, BerylBitsB20ForgeUpgradeable forge_, BerylBitsB20Token token_) {
        curve = curve_;
        forge = forge_;
        token = token_;
    }

    function buyApproveAndForge() external payable {
        curve.buy{value: msg.value}(1);
        token.approve(address(forge), 1 ether);
        forge.forge(1);
    }

    function onERC721Received(address, address, uint256 tokenId, bytes calldata) external returns (bytes4) {
        uint256[] memory ids = new uint256[](1);
        ids[0] = tokenId;
        forge.redeem(ids);
        return this.onERC721Received.selector;
    }
}
