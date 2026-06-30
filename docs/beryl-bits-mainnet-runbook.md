# Beryl Bits Mainnet Runbook

## Preconditions

- Base mainnet B20 activation is live. Do not broadcast before the registry returns `true`.
- Initial mainnet custody is intentionally deployer-held: `ADMIN_ADDRESS`, `TREASURY_ADDRESS`, `MULTISIG_ADDRESS`, and `TIMELOCK_ADDRESS` all use `0xF00e1844903586a83a7A2d8ec28f4DCB5e31DeCa`.
- `base-forge` and `base-cast` are installed.
- `.env.mainnet.example` has been copied to a local untracked env file and `DEPLOYER_PRIVATE_KEY` is supplied only through the local shell or secret manager.
- `B20_SALT` is finalized on deploy day after activation is confirmed.
- `forge build`, `forge build --sizes`, `forge test`, and `frontend/npm run build` pass.
- The current implementation has been deployed to Sepolia and smoke-tested.

## Activation Preflight

```bash
BASE_MAINNET_RPC_URL=https://mainnet.base.org bash script/mainnet-activation-preflight.sh
```

Equivalent manual check:

```bash
REG=0x8453000000000000000000000000000000000001
BASE_MAINNET_RPC_URL="${BASE_MAINNET_RPC_URL:-https://mainnet.base.org}"
ASSET_FEATURE="$(base-cast keccak "base.b20_asset")"
base-cast call "$REG" "isActivated(bytes32)(bool)" "$ASSET_FEATURE" --rpc-url "$BASE_MAINNET_RPC_URL"
```

Expected result before any mainnet broadcast:

```text
true
```

If the result is `false`, stop. `CreateBerylBitsB20Token` can revert with `FeatureNotActivated`.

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

5. Configure application governance roles:

```bash
base-forge script script/ConfigureBerylBitsGovernance.s.sol:ConfigureBerylBitsGovernance \
  --rpc-url "$BASE_MAINNET_RPC_URL" \
  --broadcast \
  --private-key "$DEPLOYER_PRIVATE_KEY"
```

6. Run smoke:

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
- Curve and forge hold B20 `MINT_ROLE` and `BURN_ROLE`.

## Pre-Launch Code Checks

- `traitSet` reverts for nonexistent or burned token ids.
- Every trait dimension changes rendered SVG output.
- Initializers reject zero critical addresses.
- Curve rejects zero payout and rescue targets.
- NFT runtime bytecode remains below `24,576` bytes.

## Production Frontend Env

Keep `frontend/env.mainnet.example` contract addresses at `0x0000000000000000000000000000000000000000` until the mainnet deploy is complete. After verification, fill production env with the fresh mainnet B20, curve, forge, NFT, and NFT start block values. Do not ship a mainnet build with Sepolia addresses.

## Do Not Run

The active system has no direct team mint, team vesting, team sell lock, per-wallet buy cap, or old proxy upgrade path. Do not revive historical scripts for those flows.
