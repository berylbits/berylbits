# AGENTS.md

## Communication

- Speak Turkish with the user unless they explicitly ask otherwise.
- Do not make speculative product or protocol changes. If the user asks to only discuss, do not edit files.
- Treat art generation as frozen product logic. Do not change SVG, trait, seed, or metadata rendering unless the user explicitly asks for an art change.

## Required Skill Context

- Use the `blueagent-b20` skill for B20-specific repo work, B20 activation checks, Base Foundry usage, roles, memos, launch/runbook review, and B20 standard questions.
- Skill file path: `/Users/mehmet/.codex/skills/b20/SKILL.md`.
- If the task touches Base B20 deploy/readiness or B20 token behavior, read that skill before acting.

## Repository State

- Repo path: `/Users/mehmet/Desktop/baseb20`.
- Current production code path is immutable app core:
  - `src/BerylBitsB20Curve.sol`
  - `src/BerylBitsB20Forge.sol`
  - `src/BerylBitsB20NFT.sol`
- Removed active app path:
  - UUPS/proxy app contracts.
  - App upgrade roles.
  - App admin/governance roles.
  - App initializers/reinitializers.
- Native B20 admin remains deployer-held. This is residual trust at the B20 layer, not app-core governance.

## Locked Protocol Decisions

- B20 is the primitive economic unit.
- NFT is a temporary `1:1` representation of one whole B20 unit.
- Curve, Forge, and NFT app contracts are normal immutable contracts.
- Treasury is fixed in the Curve constructor.
- Buy fee is fixed at `800 bps`.
- Sell payout is fixed at `9200 bps`.
- Treasury can only:
  - receive buy fees,
  - pause/unpause Curve trading,
  - rescue non-B20 tokens from Curve,
  - rescue only ETH above `curveLiability()`.
- Curve trading pause only blocks Curve buy/sell/sellTo.
- `redeem` must remain available while Curve trading is paused.
- `redeemAndSell` may fail while paused because it uses Curve sell.
- NFT Forge binding is one-time through `bindForge(address)`.

## Current Live Addresses

These Base Sepolia addresses are from the prior proxy deployment. They are live historical testnet state, not the current immutable code path.

- B20: `0xb200000000000000000000A4708E1f0d024AAf5c`
- Curve: `0xb08285f34e831C0B0dc35955A2e741FE63f1Ab7F`
- Forge: `0xE99177822ae6B0D2D80A43F3dEcCfA9779D96543`
- NFT: `0xE918e9114D0c6131a04a606740827d6885Aad026`

Before treating Sepolia as current code, perform a fresh immutable Sepolia deploy and smoke test.

## Safety Rules

- Do not push to GitHub unless the user explicitly asks.
- Do not broadcast any transaction unless the user explicitly asks.
- Do not deploy mainnet unless the user explicitly asks and mainnet activation preflight passes.
- Do not read, print, summarize, or commit private keys. `.env` may contain a private key.
- Do not commit `.env` or generated secrets.
- Do not invent deployment addresses. Update deployment records only after real successful broadcasts.
- Use `base-forge` / `base-cast` for B20 deploy and Activation Registry work when available.

## Mainnet Gate

Mainnet B20 activation must be checked before any mainnet broadcast:

```bash
BASE_MAINNET_RPC_URL=https://mainnet.base.org bash script/mainnet-activation-preflight.sh
```

If `base.b20_asset` is false, stop. No mainnet broadcast.

Mainnet deploy order:

1. `CreateBerylBitsB20Token`
2. `DeployBerylBitsSystem`
3. `GrantBerylBitsB20Roles`
4. `ConfigureBerylBitsB20Metadata`
5. Smoke test

`B20_SALT` is finalized only on mainnet deploy day.

## Verification

Run these before claiming the repo is ready:

```bash
forge test
forge build --sizes
cd frontend && npm run build
```

Current expected local status:

- `forge test`: `25/25` passing.
- `BerylBitsB20NFT` runtime: `18,451 B`, below EIP-170.
- Frontend production build passes with known wallet-package Rollup/chunk warnings.

## Documentation Rules

- Keep docs clear that current Sepolia addresses are from the prior proxy deployment until a fresh immutable deploy happens.
- Keep `frontend/env.mainnet.example` zero-address placeholders until mainnet deploy is complete.
- Keep `.env.mainnet.example` secret-free.
- If deployment records are updated, include whether the record is legacy proxy or immutable current code.
