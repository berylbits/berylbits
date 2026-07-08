# Beryl Bits

Base-native B20 primitive with a 1:1 NFT representation layer. Buy BBITS on the bonding curve, convert whole B20 units into fully onchain pixel beryl NFTs, and redeem back to the B20 unit. No floor promises.

Beryl Bits uses one shared economic unit in two forms: the native Base B20 fungible token and an ERC-721 crystal NFT. The B20 token is the primitive; the NFT is a temporary representation of one whole unit. `1 token` can be burned to forge `1 NFT`; `1 NFT` can be burned to restore `1 token`. Liquidity comes from a protocol-owned stepped bonding curve.

## Current Base Mainnet

These are the live mainnet addresses for the fresh immutable deployment. Full deployment metadata is in [`deployments/base-mainnet.json`](deployments/base-mainnet.json).

| Contract | Address |
|---|---|
| B20 token | `0xb200000000000000000000A4708E1f0d024AAf5c` |
| Curve | `0x6cB95931F668B2A8a1532701c7f81BAaE440d4Bf` |
| Forge | `0x6298a08ea0e3D376cdb28f8fae7158E25E55D9c4` |
| NFT | `0xff8A3c48952A5A2D93c91F6E6396bfDDF89c3090` |

## Current Base Sepolia

These are the live testnet addresses for a fully fresh deployment: a brand-new native B20 asset (not reused from any prior deployment) plus freshly deployed, non-upgradeable Curve/Forge/NFT. No prior Curve/Forge ever held roles on this B20 token. Full history — including the retired proxy and two abandoned intermediate generations — is in [`deployments/base-sepolia.json`](deployments/base-sepolia.json).

| Contract | Address |
|---|---|
| B20 token | `0xb20000000000000000000014d25dae62e6f28275` |
| Curve | `0xeAE661d54108AC46C9B42d1E6e4ec18Bb55cA566` |
| Forge | `0x2e1AA50aEC1c026f7Fc2828063356eB2916DE0b8` |
| NFT | `0x097DCEb9D1b2E3889dbA0305F33f73015E59e60c` |

## Current Code Status

Deployed to Base mainnet and verified with read-only onchain checks. The same code was smoke-tested on Base Sepolia (`buy -> commitForge -> reveal -> redeemAndSell` and `buy -> commitForge -> reveal -> redeem -> sell`, both cycles closed with zero open commitments). Mainnet forge smoke was intentionally not run automatically so the first NFT token ids remain unconsumed unless explicitly used.

Local verification for the immutable core:

- `forge test`: `37/37` passing.
- `forge build --sizes`: passing.
- `BerylBitsB20NFT` runtime: `18,067 B`, below EIP-170.
- `frontend npm run build`: passing.

## How It Works

```text
ETH -> buy -> Beryl Bits token -> forge -> Crystal NFT
ETH <- sell <- Beryl Bits token <- redeem <- Crystal NFT
```

- Buy and sell primitive B20 units against the curve.
- Forge converts `1 token` into `1 NFT` through a two-step commit/reveal so the trait seed can't be sniped: `commitForge` escrows the token (max `100` units per commit, to keep `reveal`'s mint loop within a safe gas budget), `reveal` (any later block, up to 256 blocks) mints using a seed bound to the commit block's hash.
- Redeem converts `1 NFT` back into `1 token`.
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

Price moves with net curve demand for the primitive unit. Forge and redeem do not move the curve; they only change whether an outstanding unit is represented as fungible B20 balance or as a live NFT.

## Architecture

| Contract | Responsibility |
|---|---|
| `BerylBitsB20Curve` | Immutable curve buy/sell, fixed 8% buy fee, fixed 92% sell payout, treasury-only trading pause and bounded rescue |
| `BerylBitsB20Forge` | Immutable `1:1` representation bridge with commit/reveal forging, primitive invariant readouts, `redeemAndSell` |
| `BerylBitsB20NFT` | Immutable sequential ERC-721 representation with one-time Forge binding, onchain JSON, and seed-derived pixel crystal SVG |
| Native B20 token | Primitive fungible unit; mint/burn roles granted to curve and forge |

Curve and forge use native B20 `mintWithMemo` / `burnWithMemo` calls so lifecycle events can be indexed by reason: buy, sell, forge, redeem, and redeem-and-sell.

The active production path is native B20 plus three normal immutable app contracts. There are no app upgrade roles, app admin roles, or proxy initializers. Treasury only receives fees, can pause Curve buy/sell, and can rescue non-B20 tokens or ETH above `curveLiability()`. Native B20 admin remains deployer-held and is documented as residual trust outside the immutable app core.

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

Tests assert that changing any trait dimension changes the rendered SVG. Founder Bit (tokenId ≤ 200) no longer renders a gold border overlay — the `Founder Bit` metadata attribute is unchanged, only the SVG frame was removed.

## Frontend

- Contract addresses are fail-loud: a missing `VITE_*_ADDRESS` throws at boot and shows a "Setup required" screen instead of silently falling back to a hardcoded address.
- An app-level error boundary plus validated numeric parsing means bad input (e.g. typing a letter into a token-id field) shows an inline error instead of blanking the page.
- Buy/sell/redeem-and-sell disable and explain themselves when Curve trading is paused; plain `redeem` stays available.
- The wallet-scoped NFT gallery shows the connected wallet's crystals with trait and rarity details, independent of the buy/forge/redeem flow.
- Forge is two steps in the UI (commit, then reveal) to match the contract. Open commitments are discovered on load via an on-chain log scan, so a closed tab never strands a pending forge.
- The active tab persists across reloads via the URL hash.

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

1. `CreateBerylBitsB20Token` with supply cap `10,000` (skip if reusing an existing B20 asset — the token interface did not change).
2. `DeployBerylBitsSystem` for fresh immutable curve, NFT, and forge contracts.
3. `GrantBerylBitsB20Roles` for B20 `MINT_ROLE` and `BURN_ROLE` on curve and forge.
4. If retiring a prior Curve/Forge on the same B20 token, revoke their `MINT_ROLE`/`BURN_ROLE` once the new roles are confirmed — otherwise both systems can mint/burn the same supply.
5. `ConfigureBerylBitsB20Metadata` for contract addresses and `team_allocation=none`.
6. Smoke test `buy -> commitForge -> reveal -> redeem/sell`.

The current mainnet deployment record lives in [`deployments/base-mainnet.json`](deployments/base-mainnet.json). The current Sepolia deployment record lives in [`deployments/base-sepolia.json`](deployments/base-sepolia.json) and reflects the immutable, commit-reveal code; the prior proxy deployment is kept there under `legacyProxyDeployment` for history. Product, architecture, and runbook docs live in [`docs/`](docs/).

## License

MIT
