# Beryl Bits Product Spec

## Summary

Beryl Bits is a Base-native B20 token/NFT conversion primitive. One economic unit can live as either `1 BBITS` fungible token or `1` crystal NFT. Users can freely move between forms at a strict `1:1` ratio.

The current product intentionally restores the original seed-based NFT variety. Crystal traits are generated from a forge-time seed and stay fixed for that token id. In the current implementation, every trait dimension has a visible SVG effect.

## Current Scope

- Native Base B20 token with `10,000` max shared supply.
- Three UUPS proxies: curve, forge, NFT.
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
| Forge | User burns BBITS and receives a crystal NFT. |
| Redeem | User burns crystal NFT and receives BBITS. |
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
| Class | Outer frame style: founder gold frame, signal corner frame, or standard dark stroke. |
| Mythic / Radiant | Rare animated sparkle/shine overlays and special edge coloring. |

## Current Base Sepolia

These addresses are the current testnet deployment record from the fresh `2026-06-30` deploy.

| Contract | Address |
|---|---|
| B20 | `0xb200000000000000000000A4708E1f0d024AAf5c` |
| Curve | `0xb08285f34e831C0B0dc35955A2e741FE63f1Ab7F` |
| Forge | `0xE99177822ae6B0D2D80A43F3dEcCfA9779D96543` |
| NFT | `0xE918e9114D0c6131a04a606740827d6885Aad026` |
