# Beryl Bits Product Spec

## Summary

Beryl Bits is a Base-native B20 primitive with a token/NFT representation layer. The native B20 asset is the economic unit. One whole unit can live as either `1 BBITS` fungible token or `1` crystal NFT, and users can freely move between forms at a strict `1:1` ratio.

The current product intentionally restores the original seed-based NFT variety. Crystal traits are generated from a forge-time seed and stay fixed for that token id. In the current implementation, every trait dimension has a visible SVG effect.

## Current Scope

- Native Base B20 token with `10,000` max shared supply.
- B20-first invariant surface on the forge contract for token units, NFT units, and total represented units.
- B20 lifecycle memos for buy, sell, forge, redeem, and redeem-and-sell indexing.
- Three immutable app contracts: curve, forge, NFT.
- Fully onchain ERC-721 metadata and SVG.
- No team allocation.
- No per-wallet buy cap.
- No team sell lock.
- No vesting contract.

## User Flows

| Flow | Result |
|---|---|
| Buy | ETH enters curve, user receives BBITS. |
| Sell | User burns BBITS through curve and receives ETH payout. |
| Forge | User escrows BBITS via `commitForge` (max 100 per commit), then `reveal`s in a later block to mint crystal NFTs with an unpredictable trait seed. |
| Redeem | User converts crystal NFTs back into BBITS. |
| Redeem and sell | User burns NFT and exits to ETH in one transaction. |

## Economics

| Parameter | Value |
|---|---:|
| Total shared supply cap | `10,000` |
| Public curve capacity | `10,000` |
| Team allocation | `none` |
| Buy fee | `800 bps` to treasury |
| Sell payout | `9200 bps` of active band |
| Forge/redeem fee | `0` |

| Public units sold | Buy price |
|---|---:|
| `0-1,250` | `0.0005 ETH` |
| `1,251-2,500` | `0.00065 ETH` |
| `2,501-3,750` | `0.00085 ETH` |
| `3,751-5,000` | `0.0011 ETH` |
| `5,001-6,250` | `0.0014 ETH` |
| `6,251-7,500` | `0.0018 ETH` |
| `7,501-8,750` | `0.0023 ETH` |
| `8,751-10,000` | `0.003 ETH` |

There is no guaranteed NFT ETH floor. The only curve exit is `NFT -> token -> sell`.

## NFT Traits

Current traits are seed-derived:

| Trait | Values |
|---|---|
| Beryl Color | Aquamarine, Emerald, Heliodor, Morganite, Goshenite, Red Beryl |
| Cut | Hex, Prism, Shard, Step, Needle, Royal |
| Facet Pattern | Plain, Cross, Crown, Deep, Star, Mythic |
| Inclusion | None, Vein, Bubble, Rutiled, Core, Ancient |
| Clarity | Clear, Bright, Glass, Prismatic, Flawless, Singular |
| Background | Base Grid, Deep Blue, Vault, Signal, Night, Abyss |
| Rare flags | Mythic, Radiant |

Visual mapping:

| Trait | Visual effect |
|---|---|
| Beryl Color | Main crystal color and shadow color. |
| Cut | Crystal silhouette bounds. |
| Facet Pattern | Interior facet line geometry; `Plain` has no added facet line. |
| Inclusion | Distinct inclusion pixels such as vein, bubbles, core, or ancient marks. |
| Clarity | Distinct highlight pixels: bright gleam, glass bars, prismatic bands, flawless center, or singular core. |
| Background | Base color and background pattern pixels. |
| Class | Outer frame style: signal corner frame, or standard dark stroke (Founder Bit no longer has a distinct gold frame; it shares the standard frame). |
| Mythic / Radiant | Rare animated sparkle/shine overlays and special edge coloring. |

## Current Base Sepolia

These addresses are a fully fresh deployment (2026-07-07): a brand-new native B20 asset plus freshly deployed, non-upgradeable Curve/Forge/NFT. No prior Curve/Forge ever held roles on this B20 token. Full deployment history is in [`deployments/base-sepolia.json`](../deployments/base-sepolia.json).

| Contract | Address |
|---|---|
| B20 | `0xb20000000000000000000014d25dae62e6f28275` |
| Curve | `0xeAE661d54108AC46C9B42d1E6e4ec18Bb55cA566` |
| Forge | `0x2e1AA50aEC1c026f7Fc2828063356eB2916DE0b8` |
| NFT | `0x097DCEb9D1b2E3889dbA0305F33f73015E59e60c` |

## Current Implementation Verification

- Immutable app contracts replace the prior proxy/UUPS path; Forge additionally moved to commit-reveal (capped at 100 units per commit) to remove seed predictability.
- Local `forge test` passes `37/37`.
- `BerylBitsB20NFT` runtime is `18,067 B`, below EIP-170.
- Art production is protected by visible trait-dimension tests and locked `previewSVG` golden hashes.
- Live on Base Sepolia: `script/b20-readiness.sh` passed; `script/sepolia-smoke.sh` completed two full `buy -> commitForge -> reveal -> redeem/sell` cycles with zero commitments left open.
