# Beryl Bits Mainnet Runbook

## Preconditions

- Base mainnet B20 activation is live for the deployment wallet.
- Final admin, treasury, multisig, and timelock addresses are confirmed.
- `base-forge` and `base-cast` are installed.
- `.env` contains the selected mainnet RPC and deployer key.
- `forge build`, `forge build --sizes`, `forge test`, and `frontend/npm run build` pass.
- The current implementation has been deployed to Sepolia and smoke-tested.

## Deploy Order

1. Create the native B20 asset:

```bash
base-forge script script/CreateBerylBitsB20Token.s.sol:CreateBerylBitsB20Token \
  --rpc-url "$BASE_MAINNET_RPC_URL" \
  --broadcast \
  --skip-simulation \
  --private-key "$DEPLOYER_PRIVATE_KEY"
```

2. Deploy fresh upgradeable proxies:

```bash
base-forge script script/DeployBerylBitsUpgradeableSystem.s.sol:DeployBerylBitsUpgradeableSystem \
  --rpc-url "$BASE_MAINNET_RPC_URL" \
  --broadcast \
  --private-key "$DEPLOYER_PRIVATE_KEY"
```

3. Grant B20 mint/burn roles to curve and forge:

```bash
base-forge script script/GrantBerylBitsB20Roles.s.sol:GrantBerylBitsB20Roles \
  --rpc-url "$BASE_MAINNET_RPC_URL" \
  --broadcast \
  --skip-simulation \
  --private-key "$DEPLOYER_PRIVATE_KEY"
```

4. Configure B20 metadata:

```bash
base-forge script script/ConfigureBerylBitsB20Metadata.s.sol:ConfigureBerylBitsB20Metadata \
  --rpc-url "$BASE_MAINNET_RPC_URL" \
  --broadcast \
  --skip-simulation \
  --private-key "$DEPLOYER_PRIVATE_KEY"
```

5. Run smoke:

```bash
bash script/sepolia-smoke.sh
```

For mainnet, either adapt the smoke env/RPC carefully or run the same calls manually with small quantities.

## Required Onchain Checks

```bash
cast call "$B20_TOKEN_ADDRESS" 'totalSupply()(uint256)'
cast call "$B20_TOKEN_ADDRESS" 'supplyCap()(uint256)'
cast call "$CURVE_PROXY_ADDRESS" 'PUBLIC_UNITS()(uint256)'
cast call "$CURVE_PROXY_ADDRESS" 'marketOutstandingUnits()(uint256)'
cast call "$CURVE_PROXY_ADDRESS" 'quoteBuy(uint256)(uint256)' 1
cast call "$CURVE_PROXY_ADDRESS" 'bandCeilings()(uint256[8])'
cast call "$FORGE_PROXY_ADDRESS" 'curve()(address)'
cast call "$NFT_PROXY_ADDRESS" 'liveSupply()(uint256)'
cast call "$NFT_PROXY_ADDRESS" 'totalMinted()(uint256)'
```

Expected launch values:

- B20 `totalSupply = 0`.
- B20 `supplyCap = 10000e18`.
- Curve `PUBLIC_UNITS = 10000`.
- Curve `marketOutstandingUnits = 0`.
- `quoteBuy(1) = 0.0005 ETH`.
- Final band ceiling is `10000`.
- B20 metadata `team_allocation = none`.

## Pre-Launch Code Checks

- `traitSet` reverts for nonexistent or burned token ids.
- Every trait dimension changes rendered SVG output.
- Initializers reject zero critical addresses.
- Curve rejects zero payout and rescue targets.
- NFT runtime bytecode remains below `24,576` bytes.

## Do Not Run

The active system has no direct team mint, team vesting, team sell lock, per-wallet buy cap, or old proxy upgrade path. Do not revive historical scripts for those flows.
