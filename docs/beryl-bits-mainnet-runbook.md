# Beryl Bits Mainnet Runbook

## Status

Mainnet deployment completed on 2026-07-09. Full record is in [`deployments/base-mainnet.json`](../deployments/base-mainnet.json).

| Contract | Address |
|---|---|
| B20 | `0xb200000000000000000000A4708E1f0d024AAf5c` |
| Curve | `0x6cB95931F668B2A8a1532701c7f81BAaE440d4Bf` |
| Forge | `0x6298a08ea0e3D376cdb28f8fae7158E25E55D9c4` |
| NFT | `0xff8A3c48952A5A2D93c91F6E6396bfDDF89c3090` |

Mainnet read-only verification passed. Mainnet forge smoke was not run automatically because it would consume early NFT token ids.

## Preconditions

- Base mainnet B20 activation is live. For any future redeploy, do not broadcast before the registry returns `true`.
- Initial mainnet custody is intentionally deployer-held. `TREASURY_ADDRESS`, `MULTISIG_ADDRESS`, and `TIMELOCK_ADDRESS` all use `0xF00e1844903586a83a7A2d8ec28f4DCB5e31DeCa`; the app core itself has no governance roles.
- `base-forge` and `base-cast` are installed.
- `.env.mainnet.example` has been copied to a local untracked env file and `DEPLOYER_PRIVATE_KEY` is supplied only through the local shell or secret manager.
- `B20_SALT` is finalized on deploy day after activation is confirmed.
- `forge build`, `forge build --sizes`, `forge test`, and `frontend/npm run build` pass.
- The immutable, commit-reveal implementation has been freshly deployed to Sepolia and smoke-tested. Satisfied as of 2026-07-07: see [`deployments/base-sepolia.json`](../deployments/base-sepolia.json) — `script/b20-readiness.sh` passed and `script/sepolia-smoke.sh` completed two full `buy -> commitForge -> reveal -> redeem/sell` cycles with zero commitments left open.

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

2. Deploy fresh immutable app contracts:

```bash
base-forge script script/DeployBerylBitsSystem.s.sol:DeployBerylBitsSystem \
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

**Fixed (previously a known gap):** this script grants `METADATA_ROLE`/`PAUSE_ROLE`/`UNPAUSE_ROLE` to `MULTISIG_ADDRESS`, then only revokes those roles from the deployer when `MULTISIG_ADDRESS != DEPLOYER_ADDRESS`. If `MULTISIG_ADDRESS == DEPLOYER_ADDRESS` (true in the current Sepolia `.env`, matching the "initial custody is deployer-held" precondition above), the revoke step is skipped so the deployer retains the roles instead of the grant/revoke canceling out and leaving no address holding them.

5. If a Curve/Forge pair on this same B20 token was deployed previously, revoke its `MINT_ROLE`/`BURN_ROLE` now that the new pair is confirmed working — otherwise both systems can mint/burn the shared supply:

```bash
MINT_ROLE=$(cast call "$B20_TOKEN_ADDRESS" 'MINT_ROLE()(bytes32)' --rpc-url "$BASE_MAINNET_RPC_URL")
BURN_ROLE=$(cast call "$B20_TOKEN_ADDRESS" 'BURN_ROLE()(bytes32)' --rpc-url "$BASE_MAINNET_RPC_URL")
cast send "$B20_TOKEN_ADDRESS" 'revokeRole(bytes32,address)' "$MINT_ROLE" "$OLD_CURVE_ADDRESS" --rpc-url "$BASE_MAINNET_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY"
cast send "$B20_TOKEN_ADDRESS" 'revokeRole(bytes32,address)' "$BURN_ROLE" "$OLD_CURVE_ADDRESS" --rpc-url "$BASE_MAINNET_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY"
cast send "$B20_TOKEN_ADDRESS" 'revokeRole(bytes32,address)' "$MINT_ROLE" "$OLD_FORGE_ADDRESS" --rpc-url "$BASE_MAINNET_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY"
cast send "$B20_TOKEN_ADDRESS" 'revokeRole(bytes32,address)' "$BURN_ROLE" "$OLD_FORGE_ADDRESS" --rpc-url "$BASE_MAINNET_RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY"
```

6. Run smoke (buy → commitForge → reveal → redeem/sell):

```bash
bash script/sepolia-smoke.sh
```

For mainnet, adapt the smoke env/RPC carefully or run the same calls manually with small quantities. `reveal` requires waiting for at least one block after `commitForge`; the script already does this. Do not reuse prior proxy addresses as proof that the immutable contracts are live.

## Required Onchain Checks

```bash
cast call "$B20_TOKEN_ADDRESS" 'totalSupply()(uint256)'
cast call "$B20_TOKEN_ADDRESS" 'supplyCap()(uint256)'
cast call "$CURVE_ADDRESS" 'PUBLIC_UNITS()(uint256)'
cast call "$CURVE_ADDRESS" 'marketOutstandingUnits()(uint256)'
cast call "$CURVE_ADDRESS" 'quoteBuy(uint256)(uint256)' 1
cast call "$CURVE_ADDRESS" 'bandCeilings()(uint256[8])'
cast call "$FORGE_ADDRESS" 'curve()(address)'
cast call "$NFT_ADDRESS" 'forge()(address)'
cast call "$NFT_ADDRESS" 'liveSupply()(uint256)'
cast call "$NFT_ADDRESS" 'totalMinted()(uint256)'
cast call "$FORGE_ADDRESS" 'totalCommittedUnits()(uint256)'
```

Expected launch values:

- B20 `totalSupply = 0`.
- B20 `supplyCap = 10000e18`.
- Curve `PUBLIC_UNITS = 10000`.
- Curve `marketOutstandingUnits = 0`.
- `quoteBuy(1) = 0.0005 ETH`.
- Final band ceiling is `10000`.
- B20 metadata `team_allocation = none`.
- Curve and forge hold B20 `MINT_ROLE` and `BURN_ROLE`; any retired Curve/Forge on the same B20 token does not.
- Forge `totalCommittedUnits = 0`.

## Pre-Launch Code Checks

- `traitSet` reverts for nonexistent or burned token ids.
- Every trait dimension changes rendered SVG output.
- Golden master `previewSVG` hashes match the locked test vectors.
- Constructors reject zero critical addresses.
- NFT `bindForge` is one-time only.
- Forge `reveal` reverts `RevealTooEarly` in the commit block and `RevealWindowExpired` after 256 blocks; `reclaim` is owner-only and only succeeds once the window has expired.
- Curve rejects zero payout and rescue targets.
- NFT runtime bytecode remains below `24,576` bytes.

## Production Frontend Env

Use the fresh mainnet B20, curve, forge, NFT, and NFT start block values from [`deployments/base-mainnet.json`](../deployments/base-mainnet.json). Do not ship a mainnet build with Sepolia addresses. Set a dedicated production `VITE_RPC_URL` in Vercel rather than relying only on public fallback endpoints.

## Do Not Run

The active system has no direct team mint, team vesting, team sell lock, per-wallet buy cap, app governance setup, or proxy upgrade path. Do not revive historical scripts for those flows.
