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
- Buy fee (`800 bps`) is pushed automatically: every `buy` sends the treasury cut
  directly in the same transaction, no claim needed.
- There is no separate sell-fee claim path in the current Curve math: the `800 bps`
  spread is realized as the buy fee pushed to treasury, while the remaining `9200 bps`
  stays in Curve as sell liability. Under normal buy/sell flow `excessETH()` should be
  `0`; `rescueExcessETH(to, amount)` is only for ETH above `curveLiability()`, such as
  accidental/direct ETH sent to Curve.
- Curve trading pause only blocks Curve buy/sell/sellTo.
- `redeem` must remain available while Curve trading is paused.
- `redeemAndSell` may fail while paused because it uses Curve sell.
- NFT Forge binding is one-time through `bindForge(address)`.
- Forge uses two-step commit/reveal (`commitForge` / `reveal` / `reclaim`), not a
  single-tx `forge(quantity)`: the trait seed is bound to `blockhash(commitBlock)`,
  which is unknown to the caller at commit time. This was an explicit, confirmed
  decision to close a rarity-sniping gap — do not revert to single-tx forge without
  the user explicitly asking again.
- `commitForge` is capped at `MAX_COMMIT_QUANTITY = 100` per commit so `reveal`'s
  mint loop can never exceed a safe block gas budget.
- NFT art: the Founder Bit tier (tokenId ≤ 200) no longer renders a gold border
  overlay — this was an explicit, confirmed art change. The `Founder Bit` metadata
  attribute is unchanged; only the SVG frame was removed. Do not restore the gold
  frame without the user explicitly asking again.

## Current Live Addresses

Current Base mainnet deployment, fresh immutable stack:

- B20: `0xb200000000000000000000A4708E1f0d024AAf5c`
- Curve: `0x6cB95931F668B2A8a1532701c7f81BAaE440d4Bf`
- Forge: `0x6298a08ea0e3D376cdb28f8fae7158E25E55D9c4`
- NFT: `0xff8A3c48952A5A2D93c91F6E6396bfDDF89c3090`

Full mainnet record is in [`deployments/base-mainnet.json`](deployments/base-mainnet.json).
Read-only onchain verification passed after deployment. Mainnet forge smoke was not
run automatically because it would consume early NFT token ids; run it only if the
user explicitly accepts that.

The current Base Sepolia deployment is a fully fresh stack: a brand-new native B20
asset (not reused from any prior deployment) plus freshly deployed, non-upgradeable
Curve/Forge/NFT. Full history (including retired proxy and abandoned intermediate
generations) is in [`deployments/base-sepolia.json`](deployments/base-sepolia.json).

- B20: `0xb20000000000000000000014d25dae62e6f28275`
- Curve: `0xeAE661d54108AC46C9B42d1E6e4ec18Bb55cA566`
- Forge: `0x2e1AA50aEC1c026f7Fc2828063356eB2916DE0b8`
- NFT: `0x097DCEb9D1b2E3889dbA0305F33f73015E59e60c`

`script/b20-readiness.sh` and `script/sepolia-smoke.sh` (commit/reveal-aware) both
pass against this deployment as of the date in `deployments/base-sepolia.json`.

## Safety Rules

- Do not push to GitHub unless the user explicitly asks.
- Do not broadcast any transaction unless the user explicitly asks.
- Do not deploy mainnet unless the user explicitly asks and mainnet activation preflight passes.
- Do not read, print, summarize, or commit private keys. `.env` may contain a private key.
- Do not commit `.env` or generated secrets.
- Do not invent deployment addresses. Update deployment records only after real successful broadcasts.
- Use `base-forge` / `base-cast` for B20 deploy and Activation Registry work when available.

## Mainnet Status

Base mainnet `base.b20_asset` activated and the fresh immutable stack was deployed
on 2026-07-09. Do not redeploy or broadcast any further mainnet transactions unless
the user explicitly asks.

For any future mainnet redeploy, activation must still be checked before broadcast:

```bash
BASE_MAINNET_RPC_URL=https://mainnet.base.org bash script/mainnet-activation-preflight.sh
```

If `base.b20_asset` is false, stop. No mainnet broadcast. If true, still require
explicit user approval before any broadcast.

Curve, Forge, and NFT are verified on Basescan (Etherscan V2 unified API,
`--chain 8453`). The B20 token itself is a factory-created precompile asset,
not separately verified the same way.

## Known Wallet-Side Quirks (not contract bugs)

- Rabby Wallet may show a false-positive "Simulation Failed" warning on `buy`/
  `sell` calls to Curve. Root-caused: Curve has overloaded `buy(uint256)` /
  `buy(uint256,uint256)` functions, and Rabby's simulator appears to mishandle
  this. Confirmed via direct `eth_call`/`estimateGas` with identical
  parameters that the transaction succeeds on-chain regardless — this is
  Rabby's own simulation backend, not a contract issue. MetaMask is unaffected
  (no pre-flight simulation of this kind).
- Any WalletConnect-based wallet (Rabby, Rainbow, Trust, etc.) needs
  `frontend/package.json`'s `overrides.qr` pinned below `0.6.0` (currently
  `0.5.5`) — RainbowKit's QR modal passes `border: 0`, which `qr@0.6.0`
  rejects with `invalid border=0`, crashing the whole app for those wallets.
  MetaMask is unaffected (no QR/WalletConnect codepath). Do not let this
  override drift back to `~0`/latest without re-checking the `qr` package's
  border validation.
- Alchemy RPC key and WalletConnect Cloud project are both domain-restricted
  to `berylbits.xyz` / `www.berylbits.xyz`. If either service is swapped or a
  new key is issued, both domains must be re-added (apex 308-redirects to
  `www`, but some services check the literal Origin before the redirect).

## Verification

Run these before claiming the repo is ready:

```bash
forge test
forge build --sizes
cd frontend && npm run build
```

Current expected local status:

- `forge test`: `37/37` passing.
- `BerylBitsB20NFT` runtime: `18,067 B`, below EIP-170.
- Frontend production build passes with known wallet-package Rollup/chunk warnings.

## Frontend Notes

- `frontend/src/config.ts` is fail-loud: missing `VITE_*_ADDRESS` env vars throw
  `ConfigMissingError` at boot (shown as a full-screen "Setup required" message via
  `main.tsx`'s error handling) instead of silently falling back to any hardcoded
  address. Never reintroduce a silent address fallback.
- `main.tsx` wraps `<App />` in an `ErrorBoundary`; `App.tsx` parses all numeric user
  input through `safeUnits`/`safeIdList`/`safeTokenId` (never raw `BigInt(...)` on
  unvalidated input) so a bad keystroke can't blank the whole page.
- Active tab persists across reloads via the URL hash (`readModeFromHash` /
  `window.history.replaceState`).
- The `nft` gallery tab is wallet-scoped: it only shows the connected wallet's own
  crystals (the earlier arbitrary "look up any token id" box was removed). Owned
  crystals load in pages of 24 with a "load more" button — both which tokens render
  and which thumbnails get fetched are capped to the current page, so a wallet
  holding hundreds of crystals doesn't unbound the page height or the RPC call
  count. Selecting a crystal opens a sticky detail panel (trait chips + SVG) next to
  the grid instead of a permanently-visible empty box.
- `wagmi.ts` uses `fallback()` across multiple public RPC endpoints
  (`publicnode.com` first, chain default second) when `VITE_RPC_URL` is unset, so
  one timing-out public endpoint doesn't leave the whole UI unable to read chain
  state. Still set a dedicated `VITE_RPC_URL` (Alchemy/QuickNode/etc.) in
  production — public endpoints are best-effort only.
- Forge UI is two-step (commit, then reveal) to match the contract; pending
  commitments are discovered on load via a `ForgeCommitted` log scan filtered by
  the connected address, not just kept in memory, so a closed tab doesn't strand
  a user mid-forge.
- Price protection defaults to `3%` (not `1%`) given expected band-crossing
  contention under concurrent trading load.

## Documentation Rules

- Keep docs clear that mainnet is the active production deployment and Sepolia is testnet history/current test deployment.
- Keep `.env.mainnet.example` secret-free.
- If deployment records are updated, include whether the record is legacy proxy or immutable current code.
