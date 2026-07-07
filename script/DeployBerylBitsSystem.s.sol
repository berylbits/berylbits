// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {BerylBitsB20Curve} from "../src/BerylBitsB20Curve.sol";
import {BerylBitsB20Forge} from "../src/BerylBitsB20Forge.sol";
import {BerylBitsB20NFT} from "../src/BerylBitsB20NFT.sol";

contract DeployBerylBitsSystem is Script {
    function run() external returns (BerylBitsB20Curve curve, BerylBitsB20Forge forge, BerylBitsB20NFT nft) {
        address treasury = vm.envAddress("TREASURY_ADDRESS");
        address token = vm.envAddress("B20_TOKEN_ADDRESS");

        vm.startBroadcast();

        curve = new BerylBitsB20Curve(token, treasury);
        nft = new BerylBitsB20NFT();
        forge = new BerylBitsB20Forge(token, address(nft), address(curve));
        nft.bindForge(address(forge));

        vm.stopBroadcast();

        console.log("Curve", address(curve));
        console.log("NFT", address(nft));
        console.log("Forge", address(forge));
        console.log("Grant native B20 MINT_ROLE and BURN_ROLE to Curve and Forge after deploy.");
    }
}
