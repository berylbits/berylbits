// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console2} from "forge-std/Script.sol";
import {BerylBitsB20NFT} from "../src/BerylBitsB20NFT.sol";

/// @notice Prints golden-master SVG hashes for selected deterministic preview seeds.
contract HashBerylBitsArt is Script {
    function run() external {
        BerylBitsB20NFT nft = new BerylBitsB20NFT();
        _log(nft, "founder", 0x4312a1fd36c10c52c539cc99f42a248f385f6f3e5269400f5acce9ea1a3c0759, 1);
        _log(nft, "standard", 0x4312a1fd36c10c52c539cc99f42a248f385f6f3e5269400f5acce9ea1a3c0759, 250);
        _log(nft, "signal", 0x4312a1fd36c10c52c539cc99f42a248f385f6f3e5269400f5acce9ea1a3c0759, 501);
        _log(nft, "royal", 0x1e07190b981a8fb023241dd209977c30b2767881d37673aab1758d11d83dbc60, 703);
    }

    function _log(BerylBitsB20NFT nft, string memory label, bytes32 seed, uint256 tokenId) internal pure {
        console2.log(label);
        console2.logBytes32(keccak256(bytes(nft.previewSVG(seed, tokenId))));
    }
}
