# Beryl Bits Roadmap

## Current Status

Completed before the immutable-core refactor:

- Restored seed-based crystal variety.
- Removed the prior market-history NFT trait experiment from the active branch.
- Removed direct team allocation, team sell lock, team vesting, and per-wallet buy cap code.
- Removed the app proxy/UUPS path and moved the production path to immutable curve/forge/NFT contracts.
- Updated frontend fallbacks (later replaced with fail-loud config, see below), env examples, docs, and deployment record.
- Completed a local contract/system scan and patched defensive validation issues.
- Improved trait rendering so each trait dimension has a visible 1:1 SVG effect and added tests that fail if a trait dimension stops affecting art.

Completed on `2026-07-07`:

- Replaced the active app core with immutable `BerylBitsB20Curve`, `BerylBitsB20Forge`, and `BerylBitsB20NFT`.
- Removed app UUPS/proxy upgrade roles, initializers, and active app governance setup.
- Added treasury-only Curve trading pause and limited rescue.
- Added one-time NFT `bindForge(address)`.
- Added `previewSVG` golden master hash coverage for art preservation.
- Moved Forge to a two-step commit/reveal (`commitForge` / `reveal` / `reclaim`) so trait seeds are bound to a commit-block hash unknown to the caller, closing a rarity-sniping gap in the original single-tx `forge(quantity)`. Reconfirmed after a mid-session reconsideration of reverting to single-tx forge — commit-reveal was kept.
- Capped `commitForge` at `MAX_COMMIT_QUANTITY = 100` per commit so `reveal`'s mint loop can never exceed a safe block gas budget (measured ~5M gas at the cap).
- Removed the Founder Bit gold border overlay from NFT art (metadata `Founder Bit` attribute unchanged, visual only) — an explicit, confirmed art change.
- Added frontend trait/rarity panel, a dedicated NFT lookup tab, pause-aware buy/sell/redeem gating, fail-loud env config, an app-level error boundary with validated numeric input parsing, on-chain discovery of a user's open commitments (via `ForgeCommitted` log scan) so a closed tab never strands a pending forge, URL-hash tab persistence across reloads, a 3% default price-protection slippage, and a scan ceiling on the owned-crystal `ownerOf` fallback to protect shared RPC endpoints under load.
- Verified local immutable core with `forge test` `37/37`, `forge build --sizes`, and frontend production build.
- Deployed a fully fresh stack to Base Sepolia — new native B20 asset plus new Curve/Forge/NFT — after two earlier immutable generations were superseded during hardening (one had its old-B20 roles left ungranted-and-revoked out of scope once the B20 itself was replaced; the other was deployed but never granted roles and is inert). Full history in `deployments/base-sepolia.json`.

Completed since (frontend hardening + mainnet-prep cleanup):

- Fixed the `ConfigureBerylBitsB20Metadata` known gap: the script now only revokes the deployer's `METADATA_ROLE`/`PAUSE_ROLE`/`UNPAUSE_ROLE` when `MULTISIG_ADDRESS != DEPLOYER_ADDRESS`, so deployer-held custody no longer grants-then-immediately-revokes the same roles into a no-owner state.
- Added multi-endpoint RPC fallback in `wagmi.ts` (`fallback()` over public endpoints when `VITE_RPC_URL` is unset) so a single timing-out public RPC no longer blanks the whole frontend.
- Made the NFT gallery tab wallet-scoped (removed the arbitrary token-id lookup; only the connected wallet's crystals show), added 24-per-page pagination with a "load more" control so thumbnail fetches and rendered tiles are bounded regardless of how many crystals a wallet holds, and redesigned the layout so a selected crystal opens a sticky detail panel instead of a permanent empty box.
- Deployer wallet is funded and ready for the mainnet broadcast sequence.

## Current Sepolia Deployment

| Contract | Address |
|---|---|
| B20 | `0xb20000000000000000000014d25dae62e6f28275` |
| Curve | `0xeAE661d54108AC46C9B42d1E6e4ec18Bb55cA566` |
| Forge | `0x2e1AA50aEC1c026f7Fc2828063356eB2916DE0b8` |
| NFT | `0x097DCEb9D1b2E3889dbA0305F33f73015E59e60c` |

Deployed and smoke-tested 2026-07-07. Full record, retired-proxy history, and role-revocation transaction hashes are in [`deployments/base-sepolia.json`](../deployments/base-sepolia.json).

Verification:

- `PUBLIC_UNITS = 10000`.
- B20 supply cap is `10000e18`.
- Initial team allocation is `none`.
- Curve and forge hold B20 mint/burn roles; the retired proxy Curve/Forge do not (revoked same day).
- `script/b20-readiness.sh` passed.
- Smoke path (`script/sepolia-smoke.sh`) covered two full `buy -> commitForge -> reveal -> redeem/redeemAndSell -> sell` cycles.
- Post-smoke: `forgeTotalCommittedUnits = 0` (no dangling commitments), `nftLiveSupply = 1`, `totalMinted = 3`.

## Remaining Before Mainnet

1. Wait for Base mainnet `base.b20_asset` activation to return `true` (checked live, not cached — see mainnet runbook "Activation Preflight"; this is the **only** remaining blocker — deployer wallet is funded and every other precondition is met).
2. Finalize the mainnet `B20_SALT` on deploy day.
3. Deploy fresh mainnet B20 + immutable curve/forge/NFT contracts (decision already made: mainnet uses a fresh B20, not a reused one — see "Mainnet Preparation Decisions" below).
4. Verify onchain reads and update production frontend env (`VITE_*_ADDRESS`, `VITE_CHAIN_ID=8453`, and set a dedicated `VITE_RPC_URL` — do not launch on the public-RPC fallback alone).

## Mainnet Preparation Decisions

- The immutable, commit-reveal code path is now live and verified on Base Sepolia; the prior proxy deployment is retired (roles revoked) but its addresses remain on record for history.
- Mainnet will use a fresh B20 plus fresh immutable curve, forge, and NFT contracts.
- Initial mainnet B20 admin and treasury custody are deployer-held at `0xF00e1844903586a83a7A2d8ec28f4DCB5e31DeCa`; app core has no governance roles.
- Frontend production env keeps zero contract placeholders until the fresh mainnet deploy is verified.
- The only deploy blocker is Base mainnet B20 asset activation.

## Known Non-Blockers

- Foundry emits lint notes for naming style, modifier size suggestions, NFT string hashing, and the preview script's `vm.writeFile`; builds/tests pass.
- Frontend production build emits third-party Rollup PURE annotation and large chunk warnings from wallet packages.
- Current testnet roles are deployer-held by user decision; the initial mainnet custody decision is also deployer-held.
