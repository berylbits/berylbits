# Beryl Bits

Base-native crystal primitive built on B20. Buy on the bonding curve, forge fully onchain pixel beryl NFTs, redeem back 1:1. No floor promises.

Beryl Bits uses one shared economic unit in two forms: the native Base B20 fungible token and an ERC-721 crystal NFT. `1 token` can be burned to forge `1 NFT`; `1 NFT` can be burned to restore `1 token`. Liquidity comes from a protocol-owned stepped bonding curve.

## Current Base Sepolia

These are the active testnet addresses for the fresh deployment from the current repository state.

| Contract | Address |
|---|---|
| B20 token | `0xb200000000000000000000A4708E1f0d024AAf5c` |
| Curve proxy | `0xb08285f34e831C0B0dc35955A2e741FE63f1Ab7F` |
| Forge proxy | `0xE99177822ae6B0D2D80A43F3dEcCfA9779D96543` |
| NFT proxy | `0xE918e9114D0c6131a04a606740827d6885Aad026` |

## How It Works

```text
ETH -> buy -> Beryl Bits token -> forge -> Crystal NFT
ETH <- sell <- Beryl Bits token <- redeem <- Crystal NFT
```

- Buy and sell tokens against the curve.
- Forge burns `1 token` and mints `1 NFT`.
- Redeem burns `1 NFT` and mints `1 token`.
- `redeemAndSell` wraps `NFT -> token -> ETH`.
- NFTs have no guaranteed ETH floor.

## Economics

| Parameter | Value |
|---|---:|
| Total shared supply cap | `10,000` |
| Public curve capacity | `10,000` |
| Team allocation | `none` |
| Per-wallet buy cap | `none` |
| Buy fee to treasury | `800 bps` |
| Sell payout | `9200 bps` of active band |
| Forge / redeem protocol fee | `0` |

| Public units sold | Buy price / token |
|---|---:|
| `0-1,250` | `0.0005 ETH` |
| `1,251-2,500` | `0.00065 ETH` |
| `2,501-3,750` | `0.00085 ETH` |
| `3,751-5,000` | `0.0011 ETH` |
| `5,001-6,250` | `0.0014 ETH` |
| `6,251-7,500` | `0.0018 ETH` |
| `7,501-8,750` | `0.0023 ETH` |
| `8,751-10,000` | `0.003 ETH` |

Price moves with net curve demand. Forge and redeem do not move the curve; they only change whether an outstanding unit is represented as a token or NFT.

## Architecture

| Contract | Responsibility |
|---|---|
| `BerylBitsB20CurveUpgradeable` | Curve buy/sell, 8% buy fee, 92% sell payout, bounded rescue |
| `BerylBitsB20ForgeUpgradeable` | `1:1` token/NFT forge, redeem, `redeemAndSell` |
| `BerylBitsB20NFTUpgradeable` | Sequential ERC-721 with onchain JSON and seed-derived pixel crystal SVG |
| Native B20 token | Fungible unit; mint/burn roles granted to curve and forge |

The active production path is native B20 plus three UUPS proxies. Legacy non-upgradeable contracts, old upgrade scripts, team vesting, direct team mint, team sell lock, and per-wallet buy cap code have been removed.

## Trait System

Every metadata trait has a visible SVG effect:

- `Beryl Color` changes the crystal palette.
- `Cut` changes the silhouette.
- `Facet Pattern` changes interior facet geometry.
- `Inclusion` changes interior imperfection marks.
- `Clarity` adds distinct highlight behavior.
- `Background` changes the field color and background pixel pattern.
- `Class` changes the outer frame.
- `Mythic` and `Radiant` add rare animated overlays.

Tests assert that changing any trait dimension changes the rendered SVG.

## Build And Test

```bash
forge build
forge build --sizes
forge test

cd frontend
npm run build
```

## Deployment Order

Use Base Foundry for native B20 precompile calls.

1. `CreateBerylBitsB20Token` with supply cap `10,000`.
2. `DeployBerylBitsUpgradeableSystem` for fresh curve, forge, and NFT proxies.
3. `GrantBerylBitsB20Roles` for B20 `MINT_ROLE` and `BURN_ROLE` on curve and forge.
4. `ConfigureBerylBitsB20Metadata` for contract addresses and `team_allocation=none`.
5. Smoke test `buy -> forge -> redeem/sell`.

Deployment details live in [`deployments/base-sepolia.json`](deployments/base-sepolia.json). Product, architecture, and runbook docs live in [`docs/`](docs/).

## License

MIT
