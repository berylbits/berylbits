# Beryl Bits Architecture

## Active Design

Beryl Bits is designed as a native Base B20 asset plus three immutable app contracts:

| Component | Responsibility |
|---|---|
| Native B20 | Primitive fungible BBITS unit, capped at `10,000e18`. |
| `BerylBitsB20Curve` | Buy/sell curve, fixed treasury fee, ETH reserve accounting, treasury-only trading pause, bounded rescue. |
| `BerylBitsB20Forge` | Converts the B20 primitive between fungible and NFT representations. No setters or pause surface. |
| `BerylBitsB20NFT` | ERC-721 representation ownership, live supply cap, one-time Forge binding, onchain metadata and SVG. |

Deployed to Base Sepolia on 2026-07-07 as a fully fresh stack: a brand-new native B20 asset (not reused from any prior deployment) plus freshly deployed, non-upgradeable Curve/Forge/NFT. No prior Curve/Forge ever held roles on this B20 token, so there was nothing to revoke on this generation; the retired proxy system's Curve/Forge (a different, earlier B20 token) had their roles revoked separately. Full deployment history — proxy, two abandoned intermediate immutable generations, and this final fresh-B20 set — is in [`deployments/base-sepolia.json`](../deployments/base-sepolia.json).

Current local verification for the immutable core is `forge test` `37/37`, `forge build --sizes` passing, `BerylBitsB20NFT` runtime `18,067 B`, and frontend production build passing. Live verification: `script/b20-readiness.sh` passed and `script/sepolia-smoke.sh` completed two full `buy -> commitForge -> reveal -> redeem/sell` cycles with zero commitments left open.

Removed from the active architecture:

- Direct team allocation.
- Team sell lock.
- Per-wallet buy cap.
- Team vesting contract.
- UUPS/proxy app upgrade surface.
- App governance roles and app admin role grants.
- Historical upgrade/redeploy scripts for old proxy layouts.

## Contract Links

| Network | Base Sepolia |
|---|---|
| B20 | `0xb20000000000000000000014d25dae62e6f28275` |
| Curve | `0xeAE661d54108AC46C9B42d1E6e4ec18Bb55cA566` |
| Forge | `0x2e1AA50aEC1c026f7Fc2828063356eB2916DE0b8` |
| NFT | `0x097DCEb9D1b2E3889dbA0305F33f73015E59e60c` |

Retired proxy deployment (2026-06-30, roles revoked 2026-07-07): Curve `0xb08285f34e831C0B0dc35955A2e741FE63f1Ab7F`, Forge `0xE99177822ae6B0D2D80A43F3dEcCfA9779D96543`, NFT `0xE918e9114D0c6131a04a606740827d6885Aad026`. Full history in [`deployments/base-sepolia.json`](../deployments/base-sepolia.json).

## Curve

`PUBLIC_UNITS = 10,000`.

| Ceiling | Buy price |
|---:|---:|
| `1,250` | `0.0005 ETH` |
| `2,500` | `0.00065 ETH` |
| `3,750` | `0.00085 ETH` |
| `5,000` | `0.0011 ETH` |
| `6,250` | `0.0014 ETH` |
| `7,500` | `0.0018 ETH` |
| `8,750` | `0.0023 ETH` |
| `10,000` | `0.003 ETH` |

Buy fee is fixed at `800 bps`; sell payout is fixed at `9200 bps`. Treasury is constructor-bound and cannot be changed. `pauseTrading` only stops Curve buy/sell. `redeem` remains open; `redeemAndSell` fails while trading is paused because it uses Curve sell. `rescueExcessETH` can only withdraw ETH above `curveLiability()`, and `rescueERC20` cannot withdraw the B20 asset.

Curve B20 mint/burn calls use native B20 memos:

- Buy mints with `MEMO_CURVE_BUY`.
- Sell burns with `MEMO_CURVE_SELL`.

## Forge

Forge is a two-step commit-reveal so trait rarity cannot be sniped from the mempool.

- `commitForge(quantity)` escrows `quantity` BBITS in the forge and records a `Commitment{user, quantity, commitBlock}`. Reserves NFT supply slots via `totalCommittedUnits`. Capped at `MAX_COMMIT_QUANTITY = 100` per commit (~5M gas for `reveal`'s mint loop at the cap, measured in tests) so `reveal` can never exceed a safe block gas budget regardless of chain gas-limit changes; larger batches need multiple commits.
- `reveal(commitmentId)` (callable by anyone, in any block strictly after `commitBlock` and before `blockhash(commitBlock)` falls out of the 256-block window) burns the escrow, derives the seed salt as `keccak256(blockhash(commitBlock), commitmentId)`, and mints `quantity` NFTs.
- `reclaim(commitmentId)` (owner-only, after `blockhash(commitBlock)` is unreachable) returns the escrowed BBITS if reveal was never called.
- `redeem(tokenIds)` burns NFTs and mints BBITS back.
- `redeemAndSell(tokenIds, minPayout)` burns NFTs, mints BBITS to forge, approves the curve, then sells to the caller.
- `fungibleSupplyUnits()`, `nonFungibleSupplyUnits()`, and `totalRepresentedUnits()` expose the primitive split across B20 balances and live NFTs.
- `primitiveInvariantHolds()` checks `totalRepresentedUnits() == curve.marketOutstandingUnits()`. Escrowed but unrevealed BBITS still counts as `fungibleSupplyUnits`, so the invariant holds across the commit window.

Forge B20 mint/burn calls use native B20 memos:

- Reveal burns with `MEMO_FORGE_REVEAL`.
- Redeem mints with `MEMO_REDEEM`.
- Redeem-and-sell mints with `MEMO_REDEEM_AND_SELL`, then the curve sell leg burns with `MEMO_CURVE_SELL`.

## NFT

The NFT contract tracks `totalMinted` and `liveSupply`. The cap uses live supply, so redeemed/burned NFTs free capacity for future forge activity. SVG and JSON metadata are generated onchain from `tokenSeed[tokenId]`. Forge is bound once with `bindForge(address)` and cannot be changed after binding.

`traitSet(tokenId)`, `tokenURI(tokenId)`, and `imageSVG(tokenId)` require the token to exist. Burned or nonexistent token ids revert rather than returning traits from an empty seed.

Trait rendering is intentionally one-to-one with metadata:

| Trait | Rendering responsibility |
|---|---|
| Beryl Color | Crystal fill/shadow palette. |
| Cut | Per-row crystal bounds. |
| Facet Pattern | Interior facet pixels. |
| Inclusion | Interior inclusion pixels. |
| Clarity | Highlight pixels. |
| Background | Background color and field pattern. |
| Class | Outer frame (Signal Bit gets a cyan corner accent; Founder Bit and Standard Bit share the default dark stroke — the Founder gold frame was removed, metadata attribute unchanged). |
| Mythic / Radiant | Rare overlays and edge colors. |

## Trust Model

B20 mint/burn roles are granted only to curve and forge. App core contracts have no upgrade/admin role system. Treasury can only receive fees, pause/unpause Curve trading, and use limited Curve rescue. Native B20 admin remains deployer-held, so the full system is not completely trustless; that residual trust lives in the native B20 layer, not in the immutable app core.

Mainnet deploy must first verify `base.b20_asset == true` through the Activation Registry. No mainnet broadcast should happen from this repository while activation is false.

## Defensive Checks

- Curve and Forge constructors reject zero critical addresses.
- NFT `bindForge` rejects zero address, non-deployer callers, and second binding.
- Curve rejects zero ETH payout/rescue recipients and zero ERC-20 rescue targets.
- Curve rescue still cannot withdraw the B20 asset or ETH needed for outstanding sell liability.

## Frontend

The frontend reads the active B20, curve, forge, and NFT addresses from `VITE_*_ADDRESS` env vars with **no fallback**: a missing address throws `ConfigMissingError` at boot and renders a full-screen "Setup required" message, so a misconfigured deploy can never silently talk to a stale contract. Buy quantity is limited only by remaining curve capacity. Sell quantity is limited by the connected wallet's BBITS balance. Forge quantity is limited to `MAX_COMMIT_QUANTITY` (100) per commit, read live from the contract.

Other frontend behavior worth knowing:

- `main.tsx` wraps the app in an error boundary; all user-entered numeric fields (trade units, forge quantity, token ids, preview id) go through validating parsers that return a safe default instead of throwing, so bad input can't blank the page.
- The `buy`/`sell` and `redeemAndSell` actions disable themselves with an explanation when `curve.tradingPaused()` is true; plain `redeem` stays enabled, matching the contract's pause semantics.
- Pending Forge commitments are recovered on load by scanning `ForgeCommitted` logs filtered by the connected address (not just kept in React state), so closing the tab between commit and reveal doesn't strand a user.
- The `nft` tab is wallet-scoped: it only shows the connected wallet's own crystals (the earlier arbitrary "look up any token id" box was removed). Crystals load in pages of 24 with a "load more" control — both rendered tiles and fetched thumbnails are capped to the current page. Selecting a crystal opens a sticky detail panel (traits + SVG) instead of a permanently-visible empty box, and the grid goes full-width when nothing is selected.
- The active tab is stored in the URL hash so a reload (or a shared link) restores the same tab instead of resetting to `buy`.
- Price protection (slippage) defaults to `3%`, not `1%`, given expected band-crossing contention under concurrent trading load.
- The owned-crystal `ownerOf` fallback scan (used when event-log indexing is incomplete) is capped at 2,000 minted tokens to avoid hammering a shared RPC endpoint as the collection grows; above that, users fall back to manual token-id entry.
- `wagmi.ts` wraps RPC transport in `fallback()` across multiple public endpoints when `VITE_RPC_URL` is unset, so one timing-out public endpoint doesn't blank the whole app. A dedicated `VITE_RPC_URL` is still required for production launch scale.
