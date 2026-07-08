// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import {Script, console} from "forge-std/Script.sol";
import {IBerylBitsB20AdminLike} from "../src/interfaces/IBerylBitsB20AdminLike.sol";

/// @notice Applies B20 issuer metadata to an existing Beryl Bits Base B20 asset.
/// @dev Requires the broadcaster to hold DEFAULT_ADMIN_ROLE and METADATA_ROLE where relevant.
contract ConfigureBerylBitsB20Metadata is Script {
    function run() external {
        IBerylBitsB20AdminLike token = IBerylBitsB20AdminLike(vm.envAddress("B20_TOKEN_ADDRESS"));
        address multisig = vm.envAddress("MULTISIG_ADDRESS");
        string memory contractUri = vm.envString("B20_CONTRACT_URI");
        string memory website = vm.envString("BERYL_BITS_WEBSITE");
        string memory docs = vm.envString("BERYL_BITS_DOCS_URI");
        string memory nft = _addressString(vm.envAddress("NFT_ADDRESS"));
        string memory forge = _addressString(vm.envAddress("FORGE_ADDRESS"));
        string memory curve = _addressString(vm.envAddress("CURVE_ADDRESS"));

        vm.startBroadcast();

        bytes32 metadataRole = token.METADATA_ROLE();
        bytes32 pauseRole = token.PAUSE_ROLE();
        bytes32 unpauseRole = token.UNPAUSE_ROLE();

        token.grantRole(metadataRole, msg.sender);

        token.updateContractURI(contractUri);
        token.updateExtraMetadata("project", "Beryl Bits");
        token.updateExtraMetadata("primitive", "B20_TO_ONCHAIN_NFT_1_TO_1");
        token.updateExtraMetadata("network", "Base");
        token.updateExtraMetadata("policy_gating", "disabled_v1");
        token.updateExtraMetadata("website", website);
        token.updateExtraMetadata("docs", docs);
        token.updateExtraMetadata("nft_contract", nft);
        token.updateExtraMetadata("forge_contract", forge);
        token.updateExtraMetadata("curve_contract", curve);
        token.updateExtraMetadata("team_allocation", "none");
        token.updateExtraMetadata("fees", "8_percent_buy_fee");

        token.grantRole(metadataRole, multisig);
        token.grantRole(pauseRole, multisig);
        token.grantRole(unpauseRole, multisig);

        // Hand operational roles off to the multisig; do not leave deployer with lingering write access.
        // Skip revocation when multisig == deployer (deployer-held custody), since revoking here
        // would immediately strip the role right back off the same address that just received it.
        if (multisig != msg.sender) {
            token.revokeRole(metadataRole, msg.sender);
            token.revokeRole(pauseRole, msg.sender);
            token.revokeRole(unpauseRole, msg.sender);
            console.log("Configured B20 metadata; roles transferred to multisig, deployer revoked.");
        } else {
            console.log("Configured B20 metadata; multisig == deployer, roles retained under deployer custody.");
        }

        vm.stopBroadcast();
    }

    function _addressString(address account) internal pure returns (string memory) {
        bytes20 value = bytes20(account);
        bytes16 symbols = "0123456789abcdef";
        bytes memory buffer = new bytes(42);
        buffer[0] = "0";
        buffer[1] = "x";
        for (uint256 i = 0; i < 20; ++i) {
            buffer[2 + i * 2] = symbols[uint8(value[i] >> 4)];
            buffer[3 + i * 2] = symbols[uint8(value[i] & 0x0f)];
        }
        return string(buffer);
    }
}
