# Beryl Bits — Next Session Handoff

> Paste this whole file as your opening message in the next conversation.

## Where things stand

Repo: `/Users/mehmet/Desktop/baseb20` (git repo, GitHub remote `berylbits/berylbits.git`, branch `codex/original-github-state`; frontend changes are merged into `main` via PR #5 and Vercel deploys `main` to production).

- **Local**: `forge test` → `37/37` passing. `forge build --sizes` → `BerylBitsB20NFT` runtime `18,067 B` (below EIP-170). `cd frontend && npm run build` → passing.
- **Live on Base Sepolia**: a fully fresh stack — brand-new native B20 asset + freshly deployed, non-upgradeable Curve/Forge/NFT. No prior Curve/Forge ever held roles on this B20 token. Addresses and full history are in [`deployments/base-sepolia.json`](../deployments/base-sepolia.json). `script/b20-readiness.sh` and `script/sepolia-smoke.sh` both pass against it.
- **Mainnet**: blocked on exactly one thing — `base.b20_asset` activation on Base mainnet. Every other precondition is met: deployer wallet is funded, the multisig role-gap script fix is in, contracts and frontend are verified. Do not attempt a mainnet broadcast until activation returns `true`.

## Core design decisions already locked in (do not silently revert)

- **Forge is two-step commit/reveal**, not single-tx. `commitForge(quantity)` escrows BBITS; `reveal(commitmentId)` (any block after commit, within 256 blocks) mints using a seed bound to `blockhash(commitBlock)`. Reconfirmed once mid-project after a reconsideration — keep it unless the user asks again. Known limitation (discussed, not fixed, low priority): since the blockhash is public one block after commit, a committer can preview the outcome and choose to let the window expire and `reclaim` (full refund, ~256 blocks/~8-9 min wait) to try again rather than reveal — this affects trait-rarity fairness, not fund safety. User explicitly decided this is not worth fixing right now.
- **`MAX_COMMIT_QUANTITY = 100`** caps `commitForge` so `reveal`'s mint loop can never blow the block gas limit (~5M gas at the cap, measured in `testRevealGasStaysBoundedAtMaxCommitQuantity`).
- **Founder Bit gold frame removed** from NFT SVG art (explicit, confirmed art change). The `Founder Bit` metadata attribute is unchanged — only the visual border overlay was dropped.
- **Frontend contract addresses are fail-loud**: missing `VITE_*_ADDRESS` env vars throw `ConfigMissingError` at boot (full-screen "Setup required" screen) instead of silently falling back to any hardcoded/stale address.
- **Price protection defaults to 3%**, not 1%, given expected band-crossing contention under concurrent trading load. This is a real fund-safety mechanism, not cosmetic.
- **NFT gallery is wallet-scoped**: only the connected wallet's crystals show (arbitrary token-id lookup was removed). Paginated 24-at-a-time with "load more"; selected crystal opens a sticky detail panel instead of a permanent empty box.
- **RPC has multi-endpoint fallback** (`wagmi.ts` `fallback()` over public endpoints) when `VITE_RPC_URL` is unset, so one timing-out endpoint doesn't blank the whole app. Still needs a dedicated paid RPC provider set in Vercel for real launch scale — not yet done.
- Pending Forge commitments are recovered on page load via an on-chain `ForgeCommitted` log scan filtered by the connected address — not just kept in React state — so a closed tab never strands a user mid-forge.

## Known open items (not yet fixed)

1. **Mainnet activation** is the only deploy blocker. Re-check with the preflight script before doing anything mainnet-related:
   ```bash
   BASE_MAINNET_RPC_URL=https://mainnet.base.org bash script/mainnet-activation-preflight.sh
   ```
2. **Dedicated production RPC provider** not yet configured in Vercel — `VITE_RPC_URL` should be set to an Alchemy/QuickNode/etc. endpoint before real launch traffic; the public-endpoint fallback is a safety net, not a scale solution.
3. **Commit-reveal preview/reroll** (see above) — known, discussed, explicitly deprioritized by the user. Do not "fix" this without being asked again.

## Rules to keep following

- Read `AGENTS.md` first in any new session — it has the full locked-decisions list, safety rules (no mainnet broadcast without explicit ask + passing preflight, no pushing to GitHub without explicit ask, never print/commit private keys), and current expected verification numbers.
- Treat NFT art (SVG/trait/seed/metadata rendering) as frozen unless the user explicitly asks for a change again.
- Any deploy/broadcast (even Sepolia) should be confirmed explicitly before running — don't assume "continue" means "broadcast."
- Never put a GitHub token, private key, or other live secret literally in a Bash command, even if the user pastes one directly and insists — ask them to authenticate via `gh auth login` (interactive, in their own terminal) instead.
- Merges/pushes to GitHub happen only when the user explicitly asks; confirm which remote branch and target (`main` vs a feature branch) before running `gh pr merge` or `git push`.

## Suggested first step next session

Ask the user what they want to work on. Most likely: (a) check mainnet B20 activation and, once live, run the mainnet deploy sequence in `docs/beryl-bits-mainnet-runbook.md`, (b) set up a dedicated production RPC provider in Vercel, or (c) something new.
