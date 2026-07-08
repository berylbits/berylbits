# Beryl Bits — Next Session Handoff

> Paste this whole file as your opening message in the next conversation.

## Where things stand

Repo: `/Users/mehmet/Desktop/baseb20` (git repo, GitHub remote `berylbits/berylbits.git`, branch `codex/original-github-state`, already pushed).

- **Local**: `forge test` → `37/37` passing. `forge build --sizes` → `BerylBitsB20NFT` runtime `18,067 B` (below EIP-170). `cd frontend && npm run build` → passing.
- **Live on Base Sepolia**: a fully fresh stack — brand-new native B20 asset + freshly deployed, non-upgradeable Curve/Forge/NFT. No prior Curve/Forge ever held roles on this B20 token. Addresses and full history (retired proxy + two abandoned intermediate immutable generations) are in [`deployments/base-sepolia.json`](../deployments/base-sepolia.json). `script/b20-readiness.sh` and `script/sepolia-smoke.sh` both pass against it.
- **Mainnet**: blocked. `base.b20_asset` activation on Base mainnet returned `false` as of the last check (`BASE_MAINNET_RPC_URL=https://mainnet.base.org bash script/mainnet-activation-preflight.sh`). This is the only remaining blocker — do not attempt a mainnet broadcast until this returns `true`.

## Core design decisions already locked in (do not silently revert)

- **Forge is two-step commit/reveal**, not single-tx. `commitForge(quantity)` escrows BBITS; `reveal(commitmentId)` (any block after commit, within 256 blocks) mints using a seed bound to `blockhash(commitBlock)`. This was reconsidered mid-session (user asked to go back to single-tx forge) and then explicitly reconfirmed — keep it unless the user asks again.
- **`MAX_COMMIT_QUANTITY = 100`** caps `commitForge` so `reveal`'s mint loop can never blow the block gas limit (~5M gas at the cap, measured in `testRevealGasStaysBoundedAtMaxCommitQuantity`).
- **Founder Bit gold frame removed** from NFT SVG art (explicit, confirmed art change). The `Founder Bit` metadata attribute is unchanged — only the visual border overlay was dropped.
- **Frontend contract addresses are fail-loud**: missing `VITE_*_ADDRESS` env vars throw `ConfigMissingError` at boot (full-screen "Setup required" screen) instead of silently falling back to any hardcoded/stale address.
- **Price protection defaults to 3%**, not 1%, given expected band-crossing contention under concurrent trading load. Keep it — it's a real fund-safety mechanism, not cosmetic (see prior discussion: without it, a buyer/seller can get a much worse price if another tx crosses a curve band first).
- Active tab persists via URL hash; there's a dedicated `nft` gallery tab (replaced the old inline "preview" box) for looking up any token's traits/rarity.
- Pending Forge commitments are recovered on page load via an on-chain `ForgeCommitted` log scan filtered by the connected address — not just kept in React state — so a closed tab never strands a user mid-forge.

## Known open items (not yet fixed)

1. **`ConfigureBerylBitsB20Metadata.s.sol` known gap**: if `MULTISIG_ADDRESS == DEPLOYER_ADDRESS` (true in the current `.env`, matching "deployer-held custody" for now), the script grants `METADATA_ROLE`/`PAUSE_ROLE`/`UNPAUSE_ROLE` to multisig then immediately revokes the same roles from the deployer — since they're the same address, the grant and revoke cancel out and **no one ends up holding these roles**. Documented in `docs/beryl-bits-mainnet-runbook.md` under "Known gap." Fix or skip this script before mainnet if custody is still deployer-held.
2. **Mainnet activation** is the only deploy blocker. Re-check with the preflight script before doing anything mainnet-related.
3. **Frontend RPC scale**: `pollingInterval: 6_000` on wagmi and a `FULL_SCAN_CEILING = 2_000` on the owned-crystal `ownerOf` fallback were added as first-pass mitigations for "thousands of concurrent users," but a production launch should still use a dedicated/paid RPC provider (not a public endpoint) — this wasn't addressed since it's an infra/ops decision, not code.

## Rules to keep following

- Read `AGENTS.md` first in any new session — it has the full locked-decisions list, safety rules (no mainnet broadcast without explicit ask + passing preflight, no pushing to GitHub without explicit ask, never print/commit private keys), and current expected verification numbers.
- Treat NFT art (SVG/trait/seed/metadata rendering) as frozen unless the user explicitly asks for a change again.
- Any deploy/broadcast (even Sepolia) should be confirmed explicitly before running — don't assume "continue" means "broadcast."
- If asked to push to GitHub, never put a token/secret literally in a Bash command — the harness's auto-mode classifier will (correctly) block it. Ask the user to push themselves or set up proper `gh auth login` / SSH credentials instead.

## Suggested first step next session

Ask the user what they want to work on — likely candidates given the state above: (a) wait for/poll mainnet B20 activation, (b) fix the `ConfigureBerylBitsB20Metadata` multisig gap, (c) revisit RPC provider strategy for launch, or (d) something new.
