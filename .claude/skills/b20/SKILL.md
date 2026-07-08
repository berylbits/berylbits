---
name: blueagent-b20
description: >
  Read, verify, launch, and manage Base-native B20 tokens (Beryl standard)
  directly from chain — variant, supply, pause, policies, roles, plus deploy
  and mint guidance. The agent reads free via RPC and signs writes with its
  own wallet. Powered by 🟦 BlueAgent.
category: blueagent
metadata:
  {
    "clawdbot": {
      "emoji": "🟦",
      "homepage": "https://blueagent.dev/app/b20",
      "requires": { "bins": ["curl", "cast"] }
    }
  }
---

# BlueAgent — B20

Read, verify, launch, and manage any Base-native B20 token. Reads are free —
the agent calls public Base RPC directly, no payment, no API key. Writes
(deploy, mint, pause…) are signed by the agent's OWN wallet — this skill never
holds keys or signs for you. Powered by 🟦 BlueAgent.

B20 is Base's native, compliance-aware token standard — a Rust precompile in
the Base node, shipped with the Beryl upgrade. Mainnet go-live is gated on-chain
by the ActivationRegistry (Base Sepolia is already active) — always run the
Step 0 isActivated check below before deploying, never assume a calendar date.
Full ERC-20 parity plus a node-level compliance toolkit.

## Key addresses (same on mainnet + Sepolia — precompiles)

- **B20Factory:** `0xB20f000000000000000000000000000000000000`
- **PolicyRegistry:** `0x8453000000000000000000000000000000000002`
- **ActivationRegistry:** `0x8453000000000000000000000000000000000001`
- **B20Created topic0:** `0xfd9bf2730513a1709722ff379a0844dfd8f997d600693c2bcc659e188bbdba0d`

RPC: `https://mainnet.base.org` · `https://sepolia.base.org`
(public RPC caps eth_getLogs at 2000 blocks per request)

## Check if an address is a B20

```
cast call 0xB20f000000000000000000000000000000000000 \
  "isB20(address)(bool)" <TOKEN> --rpc-url https://mainnet.base.org
```

## The 0xB200 prefix can be faked — only isB20 is proof

Real B20 tokens are deployed by the B20Factory and their addresses start with
`0xB200`. But that prefix is just a CREATE2 vanity convention — it is **not**
proof of anything. Any ERC-20 can mine a `0xB200…` address and even name itself
"B20". Several already have: Clanker-minted tokens literally named "B20", and
CallZap-deployed index funds, all sitting on `0xB200…` addresses while being
plain ERC-20s under the hood (they use OpenZeppelin AccessControl, so they even
emit the same `RoleRevoked` / `Paused` events a B20 would).

The address prefix and the token name prove nothing. **Only `isB20(address)` on
the B20Factory is authoritative.** Call it first, every time. If it returns
`false`, the token is a standard ERC-20 wearing B20's clothes — treat it as a
normal ERC-20 no matter what it is called or what its address looks like.

## Read core state (zero LLM — all on-chain reads)

```
cast call <TOKEN> "name()(string)"            --rpc-url <RPC>
cast call <TOKEN> "symbol()(string)"          --rpc-url <RPC>
cast call <TOKEN> "decimals()(uint8)"         --rpc-url <RPC>
cast call <TOKEN> "totalSupply()(uint256)"    --rpc-url <RPC>
cast call <TOKEN> "supplyCap()(uint256)"      --rpc-url <RPC>
```

- `supplyCap` returning `type(uint128).max` = uncapped.
- Pause: `isPaused(uint8)(bool)` per feature — TRANSFER=0, MINT=1, BURN=2.
- Policy per scope: `policyId(bytes32)(uint64)` — 0 = ALWAYS_ALLOW (open).

## Check roles (B20 omits AccessControlEnumerable — check specific wallets)

```
cast call <TOKEN> "hasRole(bytes32,address)(bool)" <ROLE_HASH> <WALLET> --rpc-url <RPC>
```

Roles (keccak256 of the name):
- `DEFAULT_ADMIN_ROLE` = `0x0000…0000` (grants/revokes all roles)
- `MINT_ROLE`, `BURN_ROLE`, `BURN_BLOCKED_ROLE` (freeze-seize),
  `PAUSE_ROLE`, `UNPAUSE_ROLE`, `METADATA_ROLE`
- Asset variant adds `OPERATOR_ROLE` (rebase multiplier + announcements)

## Browse every B20 deployed

Query B20Created events from the Factory (chunk ≤2000 blocks):

```
cast logs --address 0xB20f000000000000000000000000000000000000 \
  0xfd9bf2730513a1709722ff379a0844dfd8f997d600693c2bcc659e188bbdba0d \
  --from-block <N> --to-block <N+2000> --rpc-url <RPC>
```

Event: `B20Created(address indexed token, uint8 indexed variant, string name,
string symbol, uint8 decimals, bytes variantEventParams)`. variant: 0=ASSET,
1=STABLECOIN. The token address is topic[1], variant is topic[2].

Note: this Factory list is the only authoritative source of real B20s. An
address showing up elsewhere with a `0xB200…` prefix means nothing until it
appears here (or returns true from `isB20`).

---

# Writing to chain (the agent signs with its own wallet)

Everything below sends a transaction. The agent uses ITS OWN funded wallet and
private key. This skill provides the calldata recipe — it never holds keys.

You need **Base's Foundry build** (`base-forge`, `base-cast`) — standard
`forge` cannot simulate B20 precompiles. Install:

```
curl -L https://raw.githubusercontent.com/base/base-anvil/HEAD/foundryup/install | bash
base-foundryup
```

## Step 0 — Verify the network is activated (REQUIRED)

After the Beryl hardfork, the Activation Registry can take up to ~1 hour to
enable. Deploying before it's ready reverts with `FeatureNotActivated` (your
wallet shows it as "unable to estimate fee"). Always check first:

```
REG=0x8453000000000000000000000000000000000001
base-cast call $REG "isActivated(bytes32)(bool)" $(base-cast keccak "base.b20_asset")     --rpc-url <RPC>
base-cast call $REG "isActivated(bytes32)(bool)" $(base-cast keccak "base.b20_stablecoin") --rpc-url <RPC>
```

Proceed only if it returns `true` for the variant you're deploying. If `false`,
the network isn't live yet — use Base Sepolia to test.

## Launch a B20

The factory entry point is `createB20(variant, salt, params, initCalls)`.
Encode `params`/`initCalls` with `B20FactoryLib` (the native impl rejects
non-canonical calldata with `AbiDecodeFailed`). Minimal base-forge script:

```solidity
import {B20Constants}  from "base-std/lib/B20Constants.sol";
import {B20FactoryLib} from "base-std/lib/B20FactoryLib.sol";
import {IB20Factory}   from "base-std/interfaces/IB20Factory.sol";
import {StdPrecompiles} from "base-std/StdPrecompiles.sol";

bytes32 salt = keccak256("your-unique-salt");
// Asset: name, symbol, initial DEFAULT_ADMIN holder, decimals (6-18)
bytes memory params = B20FactoryLib.encodeAssetCreateParams("My Token","MYT",admin,18);
bytes[] memory initCalls = new bytes[](2);
initCalls[0] = B20FactoryLib.encodeGrantRole(B20Constants.MINT_ROLE, admin);
initCalls[1] = B20FactoryLib.encodeUpdateSupplyCap(1_000_000e18);  // optional; uncapped = type(uint128).max

token = StdPrecompiles.B20_FACTORY.createB20(IB20Factory.B20Variant.ASSET, salt, params, initCalls);
```

Run it with the agent's key:
```
base-forge script script/CreateToken.s.sol --rpc-url <RPC> --private-key <KEY> --broadcast
```

Stablecoin variant: `encodeStablecoinCreateParams("My USD","MUSD",admin,"USD")`
(fixed 6 decimals, immutable ISO currency code) + `B20Variant.STABLECOIN`.

`TokenAlreadyExists` = that salt is taken on this network; change the salt.

## Manage (each call needs the matching role + the agent's signature)

```
# Mint — needs MINT_ROLE
base-cast send <TOKEN> "mint(address,uint256)" <TO> <AMOUNT> --rpc-url <RPC> --private-key <KEY>

# Burn — needs BURN_ROLE
base-cast send <TOKEN> "burn(uint256)" <AMOUNT> --rpc-url <RPC> --private-key <KEY>

# Pause / unpause a feature — TRANSFER=0, MINT=1, BURN=2 — needs PAUSE_ROLE / UNPAUSE_ROLE
base-cast send <TOKEN> "pause(uint8)"   <FEATURE> --rpc-url <RPC> --private-key <KEY>
base-cast send <TOKEN> "unpause(uint8)" <FEATURE> --rpc-url <RPC> --private-key <KEY>

# Update supply cap — needs the cap-management role
base-cast send <TOKEN> "updateSupplyCap(uint256)" <CAP> --rpc-url <RPC> --private-key <KEY>
```

Before any write: confirm `isB20` is true, the network `isActivated`, and the
signing wallet `hasRole` for that operation. Minting above the supply cap fails
automatically.

## The standard

- **2 variants** — Asset (6–18 decimals, rebase multiplier, +OPERATOR_ROLE) /
  Stablecoin (fixed 6 decimals, immutable ISO currency code).
- **2 policy types** — Allowlist, Blocklist, applied per scope (transfer
  sender/receiver/executor, mint receiver).
- **Freeze-seize** = two steps: block the address (policy), then
  `burnBlocked(from, amount)` (BURN_BLOCKED_ROLE) — a deliberate compliance
  control, not a one-button rug.
- **Supply cap** = `updateSupplyCap`; sentinel `type(uint128).max` = uncapped.
- **Transfer memos** — bytes32 reference on transfer/mint/burn (invoice IDs,
  payment refs, audit trail).
- **Enforcement at node level** (precompile), not EVM. ~50% cheaper transfers.

## Before trusting a B20

1. **Confirm it's a real B20 — call `isB20` on the Factory.** The name and the
   `0xB200` prefix can both be faked; isB20 is the only proof. False = it's a
   plain ERC-20, stop treating it as a B20.
2. Check pause status — can the issuer freeze transfers, mint, or burn?
3. Check policies — is sending gated by an allowlist/blocklist?
4. Check who holds Mint and Pause — can supply be diluted or trading frozen?

> Reads reflect on-chain state at read time. Roles and policies can change.
> Advisory only — verify independently before trusting or trading a token.

## Need a hosted version?

For managed, multicall-batched B20 reads (one call, structured JSON) plus a
full UI to scan, browse the registry, deploy, and manage tokens — and a live
activity feed that cross-checks every token against the Factory so impostors
never show up — see 🟦 https://blueagent.dev/app/b20
