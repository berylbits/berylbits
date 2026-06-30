# Beryl Bits Roadmap

## Current Status

Completed on `2026-06-30`:

- Restored seed-based crystal variety.
- Removed the prior market-history NFT trait experiment from the active branch.
- Removed direct team allocation, team sell lock, team vesting, and per-wallet buy cap code.
- Removed legacy non-upgradeable contracts and obsolete upgrade/redeploy scripts.
- Deployed fresh Base Sepolia B20 + curve/forge/NFT proxies.
- Updated frontend fallbacks, env examples, docs, and deployment record.
- Completed a local contract/system scan and patched defensive validation issues.
- Improved trait rendering so each trait dimension has a visible 1:1 SVG effect and added tests that fail if a trait dimension stops affecting art.

## Current Sepolia Deployment

| Contract | Address |
|---|---|
| B20 | `0xb200000000000000000000A4708E1f0d024AAf5c` |
| Curve | `0xb08285f34e831C0B0dc35955A2e741FE63f1Ab7F` |
| Forge | `0xE99177822ae6B0D2D80A43F3dEcCfA9779D96543` |
| NFT | `0xE918e9114D0c6131a04a606740827d6885Aad026` |

Verified:

- `PUBLIC_UNITS = 10000`.
- B20 supply cap is `10000e18`.
- Initial team allocation is `none`.
- Curve and forge hold B20 mint/burn roles.
- Smoke path covered buy, forge, redeem, redeem-and-sell, and sell.
- Post-smoke cleanup left B20 supply, curve outstanding units, curve ETH, and live NFT supply at `0`; `totalMinted = 3` records the smoke mints.

## Remaining Before Mainnet

1. Wait for Base mainnet `base.b20_asset` activation to return `true`.
2. Finalize the mainnet `B20_SALT` on deploy day.
3. Run one final Base Sepolia smoke after any frontend UI polish.
4. Deploy fresh mainnet B20 + proxies.
5. Verify onchain reads and update production frontend env.

## Mainnet Preparation Decisions

- Sepolia is the active reference deployment.
- Mainnet will use a fresh B20 plus fresh curve, forge, and NFT proxies.
- Initial mainnet admin, treasury, multisig, and timelock roles are locked to the deployer address: `0xF00e1844903586a83a7A2d8ec28f4DCB5e31DeCa`.
- Frontend production env keeps zero contract placeholders until the fresh mainnet deploy is verified.
- The only deploy blocker is Base mainnet B20 asset activation.

## Known Non-Blockers

- Foundry emits lint notes for naming style, modifier size suggestions, NFT string hashing, and the preview script's `vm.writeFile`; builds/tests pass.
- Frontend production build emits third-party Rollup PURE annotation and large chunk warnings from wallet packages.
- Current testnet roles are deployer-held by user decision; the initial mainnet custody decision is also deployer-held.
