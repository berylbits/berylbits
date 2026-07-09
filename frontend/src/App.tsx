import { useEffect, useMemo, useRef, useState, type MouseEvent as ReactMouseEvent } from 'react';
import { decodeEventLog, formatEther, parseAbiItem, parseEther, zeroAddress, type Address, type Hex } from 'viem';
import {
  useAccount,
  useBlockNumber,
  usePublicClient,
  useReadContract,
  useReadContracts,
  useWaitForTransactionReceipt,
  useWriteContract,
} from 'wagmi';
import { ConnectButton } from '@rainbow-me/rainbowkit';
import { Analytics } from '@vercel/analytics/react';
import { explorer, contracts } from './config';
import { curveAbi, erc20Abi, forgeAbi, nftAbi } from './abis';
import {
  MYTHIC_PERCENT,
  RADIANT_PERCENT,
  classDistribution,
  dimensionLabels,
  rarityFor,
  type TraitDimension,
} from './rarity';

const unit = parseEther('1');
const modes = ['buy', 'forge', 'redeem', 'nft', 'activity', 'docs', 'system'] as const;
type Mode = (typeof modes)[number];

// Persist the active tab in the URL hash so a reload (or a shared link) keeps you where you were
// instead of always snapping back to 'buy'.
function readModeFromHash(): Mode {
  if (typeof window === 'undefined') return 'buy';
  const raw = window.location.hash.replace(/^#/, '');
  return (modes as readonly string[]).includes(raw) ? (raw as Mode) : 'buy';
}
type TradeSide = 'buy' | 'sell';
type ForgeStage = 'idle' | 'approving' | 'committing' | 'revealing';
type CommitmentStatus = 'pending' | 'revealed' | 'reclaimable' | 'settled';

interface LocalCommitment {
  id: bigint;
  quantity: bigint;
  commitBlock: bigint;
  status: CommitmentStatus;
}

// Persisted per wallet+chain+forge so a page reload (same browser) recovers an in-flight
// commit-reveal instantly, without depending on an RPC's eth_getLogs range limits.
function commitmentStorageKey(chainId: number, forge: string, address: string) {
  return `beryl-bits:commitments:${chainId}:${forge.toLowerCase()}:${address.toLowerCase()}`;
}

function loadStoredCommitments(chainId: number, forge: string, address: string): LocalCommitment[] {
  try {
    const raw = localStorage.getItem(commitmentStorageKey(chainId, forge, address));
    if (!raw) return [];
    const parsed = JSON.parse(raw) as Array<{ id: string; quantity: string; commitBlock: string; status: CommitmentStatus }>;
    return parsed.map((c) => ({ id: BigInt(c.id), quantity: BigInt(c.quantity), commitBlock: BigInt(c.commitBlock), status: c.status }));
  } catch {
    return [];
  }
}

function saveStoredCommitments(chainId: number, forge: string, address: string, commitments: LocalCommitment[]) {
  try {
    const openOnly = commitments.filter((c) => c.status !== 'revealed' && c.status !== 'settled');
    const serializable = openOnly.map((c) => ({
      id: c.id.toString(),
      quantity: c.quantity.toString(),
      commitBlock: c.commitBlock.toString(),
      status: c.status,
    }));
    localStorage.setItem(commitmentStorageKey(chainId, forge, address), JSON.stringify(serializable));
  } catch {
    // Storage can fail (private browsing, quota) — the RPC-based scan below is the fallback.
  }
}

const curveBands = [
  { end: 1250, price: 0.0005 },
  { end: 2500, price: 0.00065 },
  { end: 3750, price: 0.00085 },
  { end: 5000, price: 0.0011 },
  { end: 6250, price: 0.0014 },
  { end: 7500, price: 0.0018 },
  { end: 8750, price: 0.0023 },
  { end: 10000, price: 0.003 },
];

function bandIndexForUnits(value: number) {
  const index = curveBands.findIndex((band) => value <= band.end);
  return index === -1 ? curveBands.length - 1 : index;
}

/** Parse a decimal integer string safely. Returns 0n on empty/invalid input; never throws. */
function safeUnits(value: string): bigint {
  const trimmed = value.trim();
  if (!/^\d+$/.test(trimmed)) return 0n;
  try {
    return BigInt(trimmed);
  } catch {
    return 0n;
  }
}

/** Parse "1, 2, 3" or "1 2 3" into a bigint array. Silently drops non-numeric fragments. */
function safeIdList(value: string): bigint[] {
  return value
    .split(/[\s,]+/)
    .map((entry) => entry.trim())
    .filter((entry) => /^\d+$/.test(entry))
    .map((entry) => BigInt(entry));
}

/** Parse a single positive integer; returns undefined for empty/invalid input. */
function safeTokenId(value: string): bigint | undefined {
  const trimmed = value.trim();
  if (!/^\d+$/.test(trimmed)) return undefined;
  try {
    return BigInt(trimmed);
  } catch {
    return undefined;
  }
}

function eth(value?: bigint, digits = 5) {
  if (value === undefined) return '...';
  return Number(formatEther(value)).toLocaleString(undefined, { maximumFractionDigits: digits });
}

function bandPrice(value: number) {
  return value.toLocaleString(undefined, {
    minimumFractionDigits: value < 0.001 ? 4 : 3,
    maximumFractionDigits: 5,
  });
}

function percent(value: string) {
  const parsed = Number(value);
  if (!Number.isFinite(parsed) || parsed < 0) return 0;
  return Math.min(parsed, 50);
}

function withSlippageUp(value: bigint, bps: bigint) {
  return (value * (10_000n + bps)) / 10_000n;
}

function withSlippageDown(value: bigint, bps: bigint) {
  return (value * (10_000n - bps)) / 10_000n;
}

const REVEAL_WINDOW = 256n;

export function App() {
  const [mode, setMode] = useState<Mode>(readModeFromHash);
  const [tradeSide, setTradeSide] = useState<TradeSide>('buy');
  const [tradeCount, setTradeCount] = useState('1');
  const [forgeCount, setForgeCount] = useState('1');
  const [tokenIds, setTokenIds] = useState('');
  // Selected crystal in the gallery. Empty until the user clicks one of their own crystals —
  // the gallery is wallet-specific, so there is no arbitrary token-id lookup.
  const [previewId, setPreviewId] = useState('');
  // Default to 3% (not 1%) — under launch-night concurrent trading, band-crossing races are
  // common; a too-tight default just produces avoidable CostExceedsMaximum/PayoutBelowMinimum reverts.
  const [priceProtection, setPriceProtection] = useState('3');
  const [ownedTokenIds, setOwnedTokenIds] = useState<bigint[]>([]);
  const [ownedSvgs, setOwnedSvgs] = useState<Record<string, string>>({});
  const [visibleCrystalCount, setVisibleCrystalCount] = useState(24);
  const [pendingApproval, setPendingApproval] = useState<'curve' | 'forge' | null>(null);
  const [curveAllowanceOverride, setCurveAllowanceOverride] = useState<bigint | null>(null);
  const [forgeAllowanceOverride, setForgeAllowanceOverride] = useState<bigint | null>(null);
  const [forgeStage, setForgeStage] = useState<ForgeStage>('idle');
  const [localCommitments, setLocalCommitments] = useState<LocalCommitment[]>([]);
  const [activeReveal, setActiveReveal] = useState<bigint | null>(null);
  const [activeReclaim, setActiveReclaim] = useState<bigint | null>(null);
  const [commitmentDiscoveryError, setCommitmentDiscoveryError] = useState(false);
  const modeListRef = useRef<HTMLElement>(null);

  const selectedIds = useMemo(() => safeIdList(tokenIds), [tokenIds]);
  const selectedSet = useMemo(() => new Set(selectedIds.map((id) => id.toString())), [selectedIds]);
  const selectedIdCount = BigInt(Math.max(selectedIds.length, 1));
  const tradeUnits = safeUnits(tradeCount);
  const forgeUnits = safeUnits(forgeCount);
  const protectionValue = percent(priceProtection);
  const slippageBps = BigInt(Math.round(protectionValue * 100));
  const previewTokenId = safeTokenId(previewId);

  const { address, chainId, isConnected } = useAccount();
  const publicClient = usePublicClient();
  const { data: blockNumber } = useBlockNumber({ watch: true });
  const { data: hash, error, isPending: writing, writeContract } = useWriteContract();
  const { isLoading: confirming, isSuccess } = useWaitForTransactionReceipt({ hash });

  const { data, refetch } = useReadContracts({
    allowFailure: true,
    contracts: [
      { address: contracts.curve, abi: curveAbi, functionName: 'quoteBuy', args: [tradeUnits || 1n] },
      { address: contracts.curve, abi: curveAbi, functionName: 'quoteSell', args: [tradeUnits || 1n] },
      { address: contracts.curve, abi: curveAbi, functionName: 'marketOutstandingUnits' },
      { address: contracts.curve, abi: curveAbi, functionName: 'tradingPaused' },
      { address: contracts.curve, abi: curveAbi, functionName: 'PUBLIC_UNITS' },
      { address: contracts.forge, abi: forgeAbi, functionName: 'MAX_COMMIT_QUANTITY' },
      { address: contracts.b20, abi: erc20Abi, functionName: 'totalSupply' },
      { address: contracts.nft, abi: nftAbi, functionName: 'liveSupply' },
      { address: contracts.nft, abi: nftAbi, functionName: 'totalMinted' },
      ...(address
        ? [
            { address: contracts.b20, abi: erc20Abi, functionName: 'balanceOf', args: [address] },
            { address: contracts.b20, abi: erc20Abi, functionName: 'allowance', args: [address, contracts.forge] },
            { address: contracts.b20, abi: erc20Abi, functionName: 'allowance', args: [address, contracts.curve] },
            { address: contracts.nft, abi: nftAbi, functionName: 'balanceOf', args: [address] },
          ]
        : []),
    ] as any,
  });

  // Isolated from the main batch above: selectedIdCount changes on every NFT selection
  // click in the redeem tab. Keeping it in the shared useReadContracts batch meant every
  // click changed that whole batch's query key, which momentarily reset nftBalance/totalMinted
  // to undefined and re-triggered the owned-crystals scan — the "NFTs flash away and back"
  // bug in the redeem picker. Isolating it means only this one read refetches on selection.
  const { data: redeemQuoteData } = useReadContract({
    address: contracts.curve,
    abi: curveAbi,
    functionName: 'quoteSell',
    args: [selectedIdCount],
  });

  const previewIdBig = previewTokenId ?? 1n;
  const previewEnabled = previewTokenId !== undefined;
  const { data: svg } = useReadContract({
    address: contracts.nft,
    abi: nftAbi,
    functionName: 'imageSVG',
    args: [previewIdBig],
    query: { enabled: previewEnabled },
  });
  const { data: previewTraits } = useReadContract({
    address: contracts.nft,
    abi: nftAbi,
    functionName: 'traitSet',
    args: [previewIdBig],
    query: { enabled: previewEnabled },
  });

  useEffect(() => {
    setCurveAllowanceOverride(null);
    setForgeAllowanceOverride(null);
    setForgeStage('idle');
    setCommitmentDiscoveryError(false);
    // Load from localStorage first — instant, and survives a same-browser reload even if
    // the RPC-based scan below fails or the chain has moved past this RPC's log-range limit.
    if (address) {
      setLocalCommitments(loadStoredCommitments(contracts.chainId, contracts.forge, address));
    } else {
      setLocalCommitments([]);
    }
  }, [address]);

  // Keep localStorage in sync with whatever we currently believe is open, so a reveal/reclaim
  // in this tab (or a fresh discovery result) is remembered across the next page load too.
  useEffect(() => {
    if (!address) return;
    saveStoredCommitments(contracts.chainId, contracts.forge, address, localCommitments);
  }, [address, localCommitments]);

  // A commitment loaded from localStorage may already be settled on-chain (revealed or
  // reclaimed from another tab/device). Re-check the visible local list against chain state
  // so stale local entries don't linger after a smoke run, another tab, or a wallet switch.
  useEffect(() => {
    if (!address || !publicClient) return;
    if (localCommitments.length === 0) return;
    let cancelled = false;
    const client = publicClient;

    client
      .multicall({
        allowFailure: true,
        contracts: localCommitments.map((c) => ({
          address: contracts.forge,
          abi: forgeAbi,
          functionName: 'commitments' as const,
          args: [c.id] as const,
        })),
      })
      .then((results) => {
        if (cancelled) return;
        const stillOpenIds = new Set(
          localCommitments
            .filter((c, index) => {
              const result = results[index];
              if (result.status !== 'success') return true; // keep on read failure, don't drop optimistically
              const [, , , settled] = result.result as readonly [Address, bigint, bigint, boolean];
              return !settled;
            })
            .map((c) => c.id.toString()),
        );
        setLocalCommitments((prev) => {
          const next = prev.filter((c) => stillOpenIds.has(c.id.toString()));
          return next.length === prev.length ? prev : next;
        });
      })
      .catch(() => {
        // Leave local state as-is; better to show a possibly-stale commitment than to lose it.
      });

    return () => {
      cancelled = true;
    };
  }, [address, publicClient, localCommitments]);

  // Recover open commitments from chain on connect/reload. localStorage (above) already
  // covers the common same-browser-reload case instantly; this is a slower best-effort
  // supplement for a fresh browser/device. Public RPCs cap eth_getLogs block ranges (often
  // just a few thousand blocks), so a single fromBlock->latest query reliably fails once the
  // chain has moved on — we walk backward in bounded chunks instead, the same safe pattern
  // ActivityFeed already uses, and surface an explicit banner if every chunk fails rather
  // than silently looking like "no commitments".
  useEffect(() => {
    if (!address || !publicClient) return;
    let cancelled = false;
    const client = publicClient;
    const forgeCommittedEvent = parseAbiItem(
      'event ForgeCommitted(uint256 indexed commitmentId, address indexed user, uint256 quantity, uint256 commitBlock)',
    );

    async function loadOpenCommitments() {
      const collected: Array<{ commitmentId: bigint; quantity: bigint; commitBlock: bigint }> = [];
      const chunk = 1_900n;
      const floor = contracts.nftStartBlock;
      let attempted = 0;
      let succeeded = 0;

      try {
        const latest = await client.getBlockNumber();
        let to = latest;
        for (let i = 0; i < 40 && to >= floor; i += 1) {
          const from = to - chunk + 1n > floor ? to - chunk + 1n : floor;
          attempted += 1;
          try {
            const part = await client.getLogs({
              address: contracts.forge,
              event: forgeCommittedEvent,
              args: { user: address },
              fromBlock: from,
              toBlock: to,
            });
            succeeded += 1;
            for (const log of part) {
              if (log.args.commitmentId === undefined || log.args.quantity === undefined || log.args.commitBlock === undefined) continue;
              collected.push({ commitmentId: log.args.commitmentId, quantity: log.args.quantity, commitBlock: log.args.commitBlock });
            }
          } catch {
            // This chunk's range was rejected by the RPC — keep walking older chunks.
          }
          if (from === floor) break;
          to = from - 1n;
        }
      } catch {
        // getBlockNumber itself failed — treat as a full discovery failure below.
      }

      if (cancelled) return;

      // Only warn if we made no progress at all; partial coverage still merges what we found.
      if (attempted > 0 && succeeded === 0) {
        setCommitmentDiscoveryError(true);
      } else {
        setCommitmentDiscoveryError(false);
      }

      if (collected.length === 0) return;

      const settledChecks = await client.multicall({
        allowFailure: true,
        contracts: collected.map((c) => ({
          address: contracts.forge,
          abi: forgeAbi,
          functionName: 'commitments' as const,
          args: [c.commitmentId] as const,
        })),
      });

      if (cancelled) return;

      const open: LocalCommitment[] = [];
      collected.forEach((c, index) => {
        const result = settledChecks[index];
        if (result.status !== 'success') return;
        const [, , , settled] = result.result as readonly [Address, bigint, bigint, boolean];
        if (settled) return;
        open.push({ id: c.commitmentId, quantity: c.quantity, commitBlock: c.commitBlock, status: 'pending' });
      });

      if (open.length === 0) return;

      setLocalCommitments((prev) => {
        const known = new Set(prev.map((c) => c.id.toString()));
        const merged = [...prev];
        for (const c of open) {
          if (!known.has(c.id.toString())) merged.push(c);
        }
        return merged;
      });
    }

    loadOpenCommitments().catch(() => {
      if (!cancelled) setCommitmentDiscoveryError(true);
    });
    return () => {
      cancelled = true;
    };
  }, [address, publicClient]);

  const quoteBuy = data?.[0]?.result as bigint | undefined;
  const quoteSell = data?.[1]?.result as bigint | undefined;
  const redeemQuote = redeemQuoteData as bigint | undefined;
  const outstanding = data?.[2]?.result as bigint | undefined;
  const tradingPaused = data?.[3]?.result as boolean | undefined;
  const publicCap = data?.[4]?.result as bigint | undefined;
  const maxCommitQuantity = data?.[5]?.result as bigint | undefined;
  const totalSupply = data?.[6]?.result as bigint | undefined;
  const liveSupply = data?.[7]?.result as bigint | undefined;
  const totalMinted = data?.[8]?.result as bigint | undefined;
  const b20Balance = data?.[9]?.result as bigint | undefined;
  const forgeAllowance = data?.[10]?.result as bigint | undefined;
  const curveAllowance = data?.[11]?.result as bigint | undefined;
  const nftBalance = data?.[12]?.result as bigint | undefined;

  const effectiveForgeAllowance: bigint | undefined =
    forgeAllowanceOverride !== null && forgeAllowanceOverride > (forgeAllowance ?? 0n)
      ? forgeAllowanceOverride
      : forgeAllowance;
  const effectiveCurveAllowance: bigint | undefined =
    curveAllowanceOverride !== null && curveAllowanceOverride > (curveAllowance ?? 0n)
      ? curveAllowanceOverride
      : curveAllowance;

  const wrongNetwork = isConnected && chainId !== contracts.chainId;
  const busy = writing || confirming;
  const maxCost = quoteBuy === undefined ? 0n : withSlippageUp(quoteBuy, slippageBps);
  const minSell = quoteSell === undefined ? 0n : withSlippageDown(quoteSell, slippageBps);
  const minRedeemSell = redeemQuote === undefined ? 0n : withSlippageDown(redeemQuote, slippageBps);
  const forgeAmount = forgeUnits * unit;
  const needsForgeApproval = forgeAmount > 0n && (effectiveForgeAllowance ?? 0n) < forgeAmount;
  const overForgeCommitLimit = maxCommitQuantity !== undefined && forgeUnits > maxCommitQuantity;
  const MAX_REDEEM_BATCH = 100;
  const overRedeemBatchLimit = selectedIds.length > MAX_REDEEM_BATCH;
  const sellAmount = tradeUnits * unit;
  const needsCurveApproval = sellAmount > 0n && (effectiveCurveAllowance ?? 0n) < sellAmount;
  const activeTradeQuote = tradeSide === 'buy' ? quoteBuy : quoteSell;
  const busyButtonText = confirming ? 'waiting for confirmation' : 'confirm in wallet';
  const paused = tradingPaused === true;

  const currentOutstanding = Number(outstanding ?? 0n);
  const publicCapNumber = Number(publicCap ?? 10000n);
  const projectedOutstanding = Math.max(
    0,
    Math.min(publicCapNumber, tradeSide === 'buy' ? currentOutstanding + Number(tradeUnits) : currentOutstanding - Number(tradeUnits)),
  );
  const currentBandIndex = bandIndexForUnits(currentOutstanding);
  const projectedBandIndex = bandIndexForUnits(projectedOutstanding);
  const crossesBand = tradeUnits > 0n && projectedBandIndex !== currentBandIndex;
  const publicBuyRemaining = publicCap !== undefined && outstanding !== undefined && publicCap > outstanding ? publicCap - outstanding : 0n;
  const sellMaxUnits = isConnected ? (b20Balance ?? 0n) / unit : 0n;
  const tradeMaxUnits = tradeSide === 'buy' ? publicBuyRemaining : sellMaxUnits;
  const overTradeLimit = tradeUnits > tradeMaxUnits;
  const protectionPercent = protectionValue.toLocaleString(undefined, { maximumFractionDigits: 2 });

  const tradeBlockedByPause = paused;
  const redeemSellBlockedByPause = paused;
  const tradeButtonText = tradeBlockedByPause
    ? 'curve paused'
    : busy
      ? busyButtonText
      : tradeSide === 'buy'
        ? 'buy tokens'
        : needsCurveApproval
          ? 'approve curve'
          : 'sell tokens';
  const tradeOutput = tradeSide === 'buy' ? `${eth(maxCost)} eth max` : `${eth(minSell)} eth min`;

  useEffect(() => {
    if (!isSuccess) return;
    refetch();
    if (pendingApproval === 'curve') {
      setCurveAllowanceOverride((current) => ((current ?? 0n) > sellAmount ? current : sellAmount));
    }
    if (pendingApproval === 'forge') {
      setForgeAllowanceOverride((current) => ((current ?? 0n) > forgeAmount ? current : forgeAmount));
    }
    setPendingApproval(null);

    // Recover the commitmentId from the ForgeCommitted event on commit tx success.
    if (forgeStage === 'committing' && hash && publicClient) {
      publicClient
        .getTransactionReceipt({ hash: hash as Hex })
        .then((receipt) => {
          for (const log of receipt.logs) {
            if (log.address.toLowerCase() !== contracts.forge.toLowerCase()) continue;
            try {
              const decoded = decodeEventLog({ abi: forgeAbi, data: log.data, topics: log.topics });
              if (decoded.eventName !== 'ForgeCommitted') continue;
              const args = decoded.args as unknown as { commitmentId: bigint; quantity: bigint; commitBlock: bigint };
              setLocalCommitments((prev) => [
                ...prev.filter((c) => c.id !== args.commitmentId),
                {
                  id: args.commitmentId,
                  quantity: args.quantity,
                  commitBlock: args.commitBlock,
                  status: 'pending',
                },
              ]);
            } catch {
              // Not a Forge event we recognize; ignore.
            }
          }
        })
        .catch(() => {})
        .finally(() => setForgeStage('idle'));
    } else if (forgeStage === 'revealing' && activeReveal !== null) {
      setLocalCommitments((prev) => prev.map((c) => (c.id === activeReveal ? { ...c, status: 'revealed' } : c)));
      setActiveReveal(null);
      setForgeStage('idle');
    } else if (forgeStage !== 'idle' && activeReclaim !== null) {
      setLocalCommitments((prev) => prev.map((c) => (c.id === activeReclaim ? { ...c, status: 'settled' } : c)));
      setActiveReclaim(null);
      setForgeStage('idle');
    }
  }, [isSuccess]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (!address || !publicClient) {
      setOwnedTokenIds([]);
      setOwnedSvgs({});
      setVisibleCrystalCount(24);
      setPreviewId('');
      return;
    }

    let cancelled = false;
    const client = publicClient;
    const account = address.toLowerCase();
    const transferEvent = parseAbiItem('event Transfer(address indexed from, address indexed to, uint256 indexed tokenId)');

    async function loadOwnedCrystals() {
      const owners = new Map<string, string>();

      try {
        const logs = await client.getLogs({
          address: contracts.nft,
          event: transferEvent,
          fromBlock: contracts.nftStartBlock,
          toBlock: 'latest',
        });

        for (const log of logs) {
          const tokenId = log.args.tokenId?.toString();
          const to = log.args.to?.toLowerCase();
          if (!tokenId || !to) continue;
          if (to === zeroAddress) owners.delete(tokenId);
          else owners.set(tokenId, to);
        }
      } catch {
        // Some public RPCs restrict broad log queries; ownerOf scan below keeps redeem usable.
      }

      let owned = [...owners.entries()]
        .filter(([, owner]) => owner === account)
        .map(([tokenId]) => BigInt(tokenId))
        .sort((a, b) => Number(a - b));

      const expectedBalance = Number(nftBalance ?? 0n);
      const mintedCount = Number(totalMinted ?? 0n);
      // Full ownerOf scan is O(mintedCount) RPC calls — fine for a young collection, but at
      // scale (thousands of mints × concurrent users) it can hammer a shared RPC endpoint.
      // Above this ceiling, skip the fallback and let users enter token ids manually instead.
      const FULL_SCAN_CEILING = 2_000;
      if (owned.length < expectedBalance && mintedCount > 0 && mintedCount <= FULL_SCAN_CEILING) {
        const scanned: bigint[] = [];
        const chunkSize = 250;
        for (let start = 1; start <= mintedCount; start += chunkSize) {
          const end = Math.min(mintedCount, start + chunkSize - 1);
          const results = await client.multicall({
            allowFailure: true,
            contracts: Array.from({ length: end - start + 1 }, (_, index) => ({
              address: contracts.nft,
              abi: nftAbi,
              functionName: 'ownerOf',
              args: [BigInt(start + index)],
            })),
          });

          results.forEach((result, index) => {
            if (result.status === 'success' && String(result.result).toLowerCase() === account) {
              scanned.push(BigInt(start + index));
            }
          });
        }
        owned = scanned.sort((a, b) => Number(a - b));
      }

      if (!cancelled) {
        setOwnedTokenIds(owned);
      }
    }

    loadOwnedCrystals().catch(() => {
      if (!cancelled) {
        setOwnedTokenIds([]);
      }
    });

    return () => {
      cancelled = true;
    };
  }, [address, publicClient, isSuccess, nftBalance, totalMinted]);

  // Fetch crystal SVGs in bounded batches as more of the owned list becomes visible, instead
  // of capping at a fixed count forever — "load more" (visibleCrystalCount) drives the next batch.
  useEffect(() => {
    if (!address || !publicClient || ownedTokenIds.length === 0) return;

    let cancelled = false;
    const client = publicClient;
    const toFetch = ownedTokenIds.slice(0, visibleCrystalCount).filter((tokenId) => !(tokenId.toString() in ownedSvgs));
    if (toFetch.length === 0) return;

    Promise.all(
      toFetch.map(async (tokenId) => {
        const image = await client.readContract({
          address: contracts.nft,
          abi: nftAbi,
          functionName: 'imageSVG',
          args: [tokenId],
        });
        return [tokenId.toString(), image] as const;
      }),
    )
      .then((entries) => {
        if (cancelled) return;
        setOwnedSvgs((prev) => ({ ...prev, ...Object.fromEntries(entries) }));
      })
      .catch(() => {});

    return () => {
      cancelled = true;
    };
  }, [address, publicClient, ownedTokenIds, visibleCrystalCount]); // eslint-disable-line react-hooks/exhaustive-deps

  // Keep pending commitment statuses in sync with the current block height.
  useEffect(() => {
    if (blockNumber === undefined) return;
    setLocalCommitments((prev) =>
      prev.map((c) => {
        if (c.status === 'revealed' || c.status === 'settled') return c;
        // Reveal window is 256 blocks; after that only reclaim is possible.
        const stale = blockNumber > c.commitBlock + REVEAL_WINDOW;
        return { ...c, status: stale ? 'reclaimable' : 'pending' };
      }),
    );
  }, [blockNumber]);

  // Mobile: scroll the active tab into view, and keep the URL hash in sync so a reload
  // restores the current tab instead of resetting to 'buy'.
  useEffect(() => {
    const list = modeListRef.current;
    if (list) {
      const active = list.querySelector<HTMLButtonElement>('button.selected');
      if (active) active.scrollIntoView({ block: 'nearest', inline: 'center', behavior: 'smooth' });
    }
    if (typeof window !== 'undefined' && window.location.hash.replace(/^#/, '') !== mode) {
      window.history.replaceState(null, '', `#${mode}`);
    }
  }, [mode]);

  // Honor browser back/forward navigation between tabs.
  useEffect(() => {
    if (typeof window === 'undefined') return;
    const onHashChange = () => setMode(readModeFromHash());
    window.addEventListener('hashchange', onHashChange);
    return () => window.removeEventListener('hashchange', onHashChange);
  }, []);

  function ready() {
    if (!isConnected) throw new Error('connect wallet first');
    if (wrongNetwork) throw new Error('switch to the supported network');
  }

  function buy() {
    ready();
    if (tradeBlockedByPause) throw new Error('curve trading is paused');
    writeContract({ address: contracts.curve, abi: curveAbi, functionName: 'buy', args: [tradeUnits, maxCost], value: maxCost });
  }

  function commitForge() {
    ready();
    if (overForgeCommitLimit) throw new Error(`max ${maxCommitQuantity} crystals per commit`);
    if (needsForgeApproval) {
      setPendingApproval('forge');
      setForgeStage('approving');
      writeContract({ address: contracts.b20, abi: erc20Abi, functionName: 'approve', args: [contracts.forge, forgeAmount] });
      return;
    }
    setPendingApproval(null);
    setForgeStage('committing');
    writeContract({ address: contracts.forge, abi: forgeAbi, functionName: 'commitForge', args: [forgeUnits] });
  }

  function revealCommitment(commitmentId: bigint) {
    ready();
    setActiveReveal(commitmentId);
    setForgeStage('revealing');
    writeContract({ address: contracts.forge, abi: forgeAbi, functionName: 'reveal', args: [commitmentId] });
  }

  function reclaimCommitment(commitmentId: bigint) {
    ready();
    setActiveReclaim(commitmentId);
    setForgeStage('committing'); // reuse busy state
    writeContract({ address: contracts.forge, abi: forgeAbi, functionName: 'reclaim', args: [commitmentId] });
  }

  function redeem() {
    ready();
    writeContract({ address: contracts.forge, abi: forgeAbi, functionName: 'redeem', args: [selectedIds] });
  }

  function redeemAndSell() {
    ready();
    if (redeemSellBlockedByPause) throw new Error('curve trading is paused; use redeem to tokens instead');
    writeContract({ address: contracts.forge, abi: forgeAbi, functionName: 'redeemAndSell', args: [selectedIds, minRedeemSell] });
  }

  function approveCurve() {
    ready();
    setPendingApproval('curve');
    writeContract({ address: contracts.b20, abi: erc20Abi, functionName: 'approve', args: [contracts.curve, sellAmount] });
  }

  function trade() {
    ready();
    if (tradeBlockedByPause) throw new Error('curve trading is paused');
    if (tradeSide === 'buy') {
      buy();
      return;
    }
    if (needsCurveApproval) {
      approveCurve();
      return;
    }
    setPendingApproval(null);
    writeContract({ address: contracts.curve, abi: curveAbi, functionName: 'sell', args: [tradeUnits, minSell] });
  }

  function toggleTokenId(tokenId: bigint) {
    const current = new Set(selectedIds.map((id) => id.toString()));
    const key = tokenId.toString();
    if (current.has(key)) current.delete(key);
    else current.add(key);
    setTokenIds([...current].join(', '));
  }

  const activeCommitments = localCommitments.filter((c) => c.status !== 'revealed' && c.status !== 'settled');

  return (
    <main className="app">
      <header className="topbar">
        <div>
          <p className="mark">beryl bits</p>
          <p className="submark">built on Base B20 standard</p>
        </div>
        <div className="topbar-actions">
          <a href="https://x.com/berylbits" target="_blank" rel="noopener noreferrer" className="social-link">
            x
          </a>
          <a href="https://opensea.io/collection/berylbits" target="_blank" rel="noopener noreferrer" className="social-link">
            opensea
          </a>
          <ConnectButton accountStatus="address" chainStatus="name" showBalance={false} />
        </div>
      </header>

      {paused ? (
        <div className="pause-banner" role="alert">
          <strong>Curve trading paused.</strong> Buy, sell, and redeem-and-sell are disabled until treasury unpauses. Redeem to tokens stays available.
        </div>
      ) : null}

      <section className="hero">
        <div className="hero-text">
          <span className="eyebrow">native B20 primitive on Base</span>
          <h1>one unit. two representations.</h1>
          <p>BBITS is the primitive. A crystal NFT is a temporary 1:1 representation designed to redeem back into the B20 unit.</p>
          <div className="primitive-strip" aria-label="B20 primitive invariant">
            <span>B20 token</span>
            <strong>1 BBITS</strong>
            <span>crystal NFT</span>
            <strong>1 live NFT</strong>
          </div>
        </div>
        <div className="hero-stone">
          <Crystal />
        </div>
      </section>

      <section className="console">
        <aside ref={modeListRef} className="mode-list" aria-label="actions">
          {modes.map((item) => (
            <button key={item} className={mode === item ? 'selected' : ''} onClick={() => setMode(item)}>
              <span>{item}</span>
              <small>{copy[item].short}</small>
            </button>
          ))}
        </aside>

        <section className="action-surface">
          <div className="action-head">
            <p>{copy[mode].kicker}</p>
            <h2>{copy[mode].title}</h2>
          </div>

          {mode === 'buy' && (
            <div className="swap-panel">
              <div className="segmented" aria-label="trade direction">
                <button className={tradeSide === 'buy' ? 'active' : ''} onClick={() => setTradeSide('buy')}>buy</button>
                <button className={tradeSide === 'sell' ? 'active' : ''} onClick={() => setTradeSide('sell')}>sell</button>
              </div>
              <div className="swap-box">
                <span>token units</span>
                <strong>{tradeUnits.toString()} tokens</strong>
                <input value={tradeCount} onChange={(event) => setTradeCount(event.target.value)} inputMode="numeric" aria-label="token units" />
              </div>
              <div className="swap-arrow">↓</div>
              <div className="swap-box output">
                <span>{tradeSide === 'buy' ? 'pay up to' : 'receive at least'}</span>
                <strong>{tradeOutput}</strong>
                <small>raw quote: {eth(activeTradeQuote)} eth · price protection {protectionPercent}%</small>
              </div>
              {tradeSide === 'buy' && tradeUnits > 0n ? (
                <p className="fee-note">
                  An immediate buy then sell returns less than you paid. You profit only if net curve demand later moves the price into a higher band.
                </p>
              ) : null}
              {overTradeLimit ? (
                <div className="notice" role="alert">
                  {tradeSide === 'buy'
                    ? `only ${tradeMaxUnits.toString()} public token${tradeMaxUnits === 1n ? '' : 's'} remain on the curve.`
                    : `you only hold ${tradeMaxUnits.toString()} token${tradeMaxUnits === 1n ? '' : 's'} to sell.`}
                </div>
              ) : null}
              {crossesBand ? (
                <div className="notice" role="status">
                  this swap crosses a curve price band. if another transaction lands first, 1% protection may revert. reduce size or use 3-5% during launch.
                </div>
              ) : null}
              {tradeSide === 'sell' ? (
                <Readout label="curve allowance" value={needsCurveApproval ? `${eth(effectiveCurveAllowance)} tokens approved` : 'ready to sell'} />
              ) : null}
              <div className="protection-row">
                <Field label="price protection %" value={priceProtection} onChange={setPriceProtection} />
                <div className="protection-presets" aria-label="price protection presets">
                  {['1', '3', '5'].map((value) => (
                    <button key={value} className={priceProtection === value ? 'active' : ''} onClick={() => setPriceProtection(value)} type="button">
                      {value}%
                    </button>
                  ))}
                </div>
              </div>
              <button
                className="button primary full"
                disabled={busy || tradeUnits === 0n || overTradeLimit || activeTradeQuote === undefined || tradeBlockedByPause}
                onClick={trade}
                title={tradeBlockedByPause ? 'curve trading is paused by treasury' : undefined}
              >
                {overTradeLimit ? (tradeSide === 'buy' ? 'over public cap' : 'over balance') : tradeButtonText}
              </button>
              <CurveGraph outstanding={outstanding} publicCap={publicCap} quoteBuy={quoteBuy} quoteSell={quoteSell} tradeUnits={tradeUnits} tradeSide={tradeSide} />
            </div>
          )}

          {mode === 'forge' && (
            <div className="action-grid">
              <Field label={`crystals to forge (max ${maxCommitQuantity?.toString() ?? '100'} per commit)`} value={forgeCount} onChange={setForgeCount} />
              <Readout label="token balance" value={eth(b20Balance)} />
              <Readout label="forge allowance" value={eth(effectiveForgeAllowance)} />
              <Readout
                label="next step"
                value={
                  overForgeCommitLimit
                    ? 'reduce quantity'
                    : needsForgeApproval
                      ? 'approve token spend'
                      : forgeStage === 'committing'
                        ? 'commit tx pending'
                        : 'commit for a future block'
                }
              />
              {overForgeCommitLimit ? (
                <div className="notice" role="alert">
                  a single commit can mint at most {maxCommitQuantity?.toString()} crystals (keeps reveal gas safely bounded). split larger batches into multiple commits.
                </div>
              ) : null}
              <button className="button primary full" disabled={busy || forgeUnits === 0n || overForgeCommitLimit} onClick={commitForge}>
                {overForgeCommitLimit ? 'over per-commit limit' : busy ? busyButtonText : needsForgeApproval ? 'approve forge' : 'commit forge (step 1 of 2)'}
              </button>
              <p className="fee-note">
                Trait seeds are bound to the block after your commit tx. This makes rarity outcomes unpredictable at commit time. You'll reveal in a follow-up tx once the next block is mined.
              </p>
              {commitmentDiscoveryError ? (
                <div className="notice" role="status">
                  couldn't scan the network for older commitments on this RPC — commitments made in this browser still show below. if you're missing one from another device, try again shortly or check the forge contract on the explorer with your commitment id.
                </div>
              ) : null}
              <PendingCommitments
                commitments={activeCommitments}
                currentBlock={blockNumber}
                busy={busy}
                onReveal={revealCommitment}
                onReclaim={reclaimCommitment}
              />
            </div>
          )}

          {mode === 'redeem' && (
            <div className="action-grid">
              <Field label="selected nft ids" value={tokenIds} onChange={setTokenIds} placeholder="select below or type 5, 6" />
              <Readout label="nft balance" value={nftBalance?.toString() ?? '...'} />
              <Readout label="redeem + sell quote" value={`${eth(redeemQuote)} eth`} />
              <Readout label="selected" value={`${selectedIds.length} crystal${selectedIds.length === 1 ? '' : 's'}`} />
              <OwnedCrystals
                ownedTokenIds={ownedTokenIds}
                ownedSvgs={ownedSvgs}
                selectedSet={selectedSet}
                expectedBalance={nftBalance}
                connected={isConnected}
                onToggle={toggleTokenId}
                visibleCount={visibleCrystalCount}
                onLoadMore={() => setVisibleCrystalCount((count) => count + 24)}
              />
              <button
                className="button primary full"
                disabled={busy || selectedIds.length === 0 || redeemSellBlockedByPause || overRedeemBatchLimit}
                onClick={redeemAndSell}
                title={redeemSellBlockedByPause ? 'curve paused — use redeem to tokens' : overRedeemBatchLimit ? `select at most ${MAX_REDEEM_BATCH} crystals per batch` : undefined}
              >
                {overRedeemBatchLimit ? `max ${MAX_REDEEM_BATCH} per batch` : redeemSellBlockedByPause ? 'curve paused' : busy ? busyButtonText : 'redeem + sell selected'}
              </button>
              <button className="button secondary full" disabled={busy || selectedIds.length === 0 || overRedeemBatchLimit} onClick={redeem}>
                {overRedeemBatchLimit ? `max ${MAX_REDEEM_BATCH} per batch` : 'redeem selected to tokens'}
              </button>
            </div>
          )}

          {mode === 'nft' && (
            !isConnected ? (
              <div className="nft-gallery single">
                <p className="empty-state">connect your wallet to view your crystal collection.</p>
              </div>
            ) : (
              <div className={previewEnabled ? 'nft-gallery' : 'nft-gallery single'}>
                <div className="gallery-owned">
                  <div className="gallery-owned-head">
                    <h3>your crystals</h3>
                    {nftBalance !== undefined ? <span className="gallery-count">{nftBalance.toString()} held</span> : null}
                  </div>
                  <OwnedCrystals
                    ownedTokenIds={ownedTokenIds}
                    ownedSvgs={ownedSvgs}
                    selectedSet={new Set(previewEnabled ? [previewIdBig.toString()] : [])}
                    expectedBalance={nftBalance}
                    connected={isConnected}
                    onToggle={(tokenId) => setPreviewId(previewId === tokenId.toString() ? '' : tokenId.toString())}
                    visibleCount={visibleCrystalCount}
                    onLoadMore={() => setVisibleCrystalCount((count) => count + 24)}
                  />
                </div>
                {previewEnabled ? (
                  <aside className="preview">
                    <div className="preview-head">
                      <h3>crystal #{previewIdBig.toString()}</h3>
                      <button className="preview-close" onClick={() => setPreviewId('')} aria-label="close detail">×</button>
                    </div>
                    <div className="svg-box" dangerouslySetInnerHTML={{ __html: svg ?? '<span>loading crystal…</span>' }} />
                    <TraitPanel tokenId={previewIdBig} traits={previewTraits as TraitTuple | undefined} />
                  </aside>
                ) : null}
              </div>
            )
          )}

          {mode === 'activity' && <ActivityFeed publicClient={publicClient} refreshKey={isSuccess} />}

          {mode === 'docs' && <DocsPanel />}

          {mode === 'system' && (
            <div className="system-grid">
              <Readout label="outstanding" value={`${outstanding?.toString() ?? '...'}/${publicCap?.toString() ?? '10000'}`} />
              <Readout label="token supply" value={eth(totalSupply)} />
              <Readout label="live nfts" value={liveSupply?.toString() ?? '...'} />
              <Readout label="total minted" value={totalMinted?.toString() ?? '...'} />
              <Readout label="curve trading" value={tradingPaused === undefined ? 'unknown' : tradingPaused ? 'paused' : 'open'} />
              <AddressRow label="Base B20 asset contract" address={contracts.b20} />
              <AddressRow label="curve" address={contracts.curve} />
              <AddressRow label="forge" address={contracts.forge} />
              <AddressRow label="nft" address={contracts.nft} />
              <button className="button secondary" onClick={() => refetch()}>refresh</button>
            </div>
          )}
        </section>

        <aside className="state-rail">
          <div className="balances">
            <Readout label="your tokens" value={eth(b20Balance)} />
            <Readout label="your nfts" value={nftBalance?.toString() ?? '...'} />
          </div>
          <button className="button secondary full" onClick={() => setMode('nft')}>browse nft gallery</button>
          <p className="risk">curve price changes with net demand. crystals do not have a guaranteed eth floor.</p>
        </aside>
      </section>

      <footer className="status">
        <span aria-live="polite">
          {confirming
            ? 'waiting for confirmation'
            : isSuccess
              ? 'transaction confirmed'
              : wrongNetwork
                ? 'switch wallet to supported network'
                : 'ready'}
        </span>
        {hash ? (
          <a href={`${explorer}/tx/${hash}`} target="_blank" rel="noreferrer">
            view tx
          </a>
        ) : null}
        {error ? <span className="error">{friendlyError(error.message)}</span> : null}
      </footer>
      <Analytics />
    </main>
  );
}

const copy = {
  buy: { short: 'eth to token', kicker: 'trade', title: 'buy or sell Beryl Bits tokens' },
  forge: { short: 'B20 to NFT', kicker: 'representation', title: 'commit + reveal a crystal NFT' },
  redeem: { short: 'NFT to B20', kicker: 'representation', title: 'convert crystal nfts back into B20 units' },
  nft: { short: 'gallery', kicker: 'gallery', title: 'your crystal collection' },
  activity: { short: 'live feed', kicker: 'activity', title: 'recent crystal activity' },
  docs: { short: 'primitive', kicker: 'docs', title: 'B20 primitive model' },
  system: { short: 'contracts', kicker: 'system', title: 'current primitive state' },
} satisfies Record<Mode, { short: string; kicker: string; title: string }>;

function friendlyError(message: string) {
  if (message.includes('User rejected') || message.includes('User denied')) return 'transaction rejected in wallet.';
  if (message.includes('insufficient funds')) return 'not enough eth for this transaction and gas.';
  if (message.includes('TradingPaused')) return 'curve trading is paused — try again after treasury unpauses.';
  if (message.includes('RevealTooEarly')) return 'wait for the next block, then reveal your commitment.';
  if (message.includes('RevealWindowExpired')) return 'reveal window expired (>256 blocks). use reclaim to recover your tokens.';
  if (message.includes('QuantityExceedsCommitLimit')) return 'too many crystals for one commit — split into smaller batches.';
  if (message.includes('execution reverted')) return 'transaction reverted. check balance, allowance, price protection, or selected nft ownership.';
  if (message.includes('Connector not connected')) return 'connect wallet first.';
  return message.split('\n')[0] || 'transaction failed.';
}

function Field({ label, value, onChange, placeholder }: { label: string; value: string; onChange: (value: string) => void; placeholder?: string }) {
  return (
    <label className="field">
      <span>{label}</span>
      <input value={value} placeholder={placeholder} onChange={(event) => onChange(event.target.value)} />
    </label>
  );
}

function Readout({ label, value }: { label: string; value: string }) {
  return (
    <div className="readout">
      <span>{label}</span>
      <strong>{value}</strong>
    </div>
  );
}

type TraitTuple = {
  berylColor: string;
  cut: string;
  facetPattern: string;
  inclusion: string;
  clarity: string;
  backgroundName: string;
  className: string;
  mythic: boolean;
  radiant: boolean;
};

function TraitPanel({ tokenId, traits }: { tokenId: bigint; traits?: TraitTuple }) {
  if (!traits) return <p className="empty-state small">select a live token id to see traits.</p>;

  const rows: { dimension: TraitDimension; value: string }[] = [
    { dimension: 'berylColor', value: traits.berylColor },
    { dimension: 'cut', value: traits.cut },
    { dimension: 'facetPattern', value: traits.facetPattern },
    { dimension: 'inclusion', value: traits.inclusion },
    { dimension: 'clarity', value: traits.clarity },
    { dimension: 'backgroundName', value: traits.backgroundName },
  ];

  const cls = classDistribution(tokenId);

  return (
    <div className="trait-panel">
      <div className="trait-badges" aria-label="rare tier badges">
        {traits.mythic ? <span className="trait-badge mythic">MYTHIC · {MYTHIC_PERCENT}%</span> : null}
        {traits.radiant ? <span className="trait-badge radiant">RADIANT · {RADIANT_PERCENT}%</span> : null}
      </div>
      <div className="trait-chips">
        {rows.map((row) => {
          const rarity = rarityFor(row.dimension, row.value);
          return (
            <div className="trait-chip" key={row.dimension}>
              <span className="trait-dim">{dimensionLabels[row.dimension]}</span>
              <strong className="trait-val">{row.value}</strong>
              <small className="trait-rarity">{rarity !== undefined ? `${rarity}%` : '—'}</small>
            </div>
          );
        })}
        <div className="trait-chip class-chip">
          <span className="trait-dim">Class</span>
          <strong className="trait-val">{cls.name}</strong>
          <small className="trait-rarity">{cls.note}</small>
        </div>
      </div>
    </div>
  );
}

function PendingCommitments({
  commitments,
  currentBlock,
  busy,
  onReveal,
  onReclaim,
}: {
  commitments: LocalCommitment[];
  currentBlock?: bigint;
  busy: boolean;
  onReveal: (id: bigint) => void;
  onReclaim: (id: bigint) => void;
}) {
  if (commitments.length === 0) {
    return <p className="empty-state small">no pending commitments. commit to start a forge.</p>;
  }
  return (
    <div className="commitment-list">
      {commitments.map((c) => {
        const isReady = currentBlock !== undefined && currentBlock > c.commitBlock;
        const isStale = c.status === 'reclaimable';
        return (
          <div key={c.id.toString()} className={`commitment-row ${c.status}`}>
            <div>
              <strong>commitment #{c.id.toString()}</strong>
              <small>
                {c.quantity.toString()} crystal{c.quantity === 1n ? '' : 's'} · block {c.commitBlock.toString()}
              </small>
            </div>
            {isStale ? (
              <button className="button secondary" disabled={busy} onClick={() => onReclaim(c.id)}>
                reclaim tokens
              </button>
            ) : (
              <button className="button primary" disabled={busy || !isReady} onClick={() => onReveal(c.id)}>
                {isReady ? 'reveal now (step 2 of 2)' : 'waiting for next block…'}
              </button>
            )}
          </div>
        );
      })}
    </div>
  );
}

function OwnedCrystals(props: {
  ownedTokenIds: bigint[];
  ownedSvgs: Record<string, string>;
  selectedSet: Set<string>;
  expectedBalance?: bigint;
  connected: boolean;
  onToggle: (tokenId: bigint) => void;
  visibleCount: number;
  onLoadMore: () => void;
}) {
  if (props.ownedTokenIds.length === 0) {
    const message = !props.connected
      ? 'connect wallet to load your crystals.'
      : props.expectedBalance === undefined
        ? 'loading your crystals...'
        : props.expectedBalance > 0n
          ? 'scanning your crystals…'
          : 'this wallet does not hold any crystals yet.';
    return <p className="empty-state">{message}</p>;
  }

  const visible = props.ownedTokenIds.slice(0, props.visibleCount);
  const remaining = props.ownedTokenIds.length - visible.length;

  return (
    <>
      <div className="owned-grid">
        {visible.map((tokenId) => {
          const key = tokenId.toString();
          return (
            <button key={key} className={props.selectedSet.has(key) ? 'owned-token selected' : 'owned-token'} aria-pressed={props.selectedSet.has(key)} onClick={() => props.onToggle(tokenId)}>
              <div className="crystal-thumb" dangerouslySetInnerHTML={{ __html: props.ownedSvgs[key] ?? '<span>loading…</span>' }} />
              <span>#{key}</span>
            </button>
          );
        })}
      </div>
      {remaining > 0 && (
        <div className="load-more-row">
          <button className="button secondary" onClick={props.onLoadMore}>
            load {Math.min(remaining, 24)} more · {remaining} left
          </button>
        </div>
      )}
    </>
  );
}

function ActivityFeed({ publicClient, refreshKey }: { publicClient: ReturnType<typeof usePublicClient>; refreshKey: boolean }) {
  const [events, setEvents] = useState<Array<{ key: string; kind: 'forged' | 'redeemed' | 'transferred'; id: string; actor: string; block: bigint }>>([]);
  const [state, setState] = useState<'loading' | 'ready' | 'error'>('loading');

  useEffect(() => {
    if (!publicClient) return;
    let cancelled = false;
    const client = publicClient;
    const transferEvent = parseAbiItem('event Transfer(address indexed from, address indexed to, uint256 indexed tokenId)');

    async function load() {
      setState('loading');
      try {
        const latest = await client.getBlockNumber();
        const floor = contracts.nftStartBlock;
        const chunk = 1900n;
        const collected: Array<{ key: string; kind: 'forged' | 'redeemed' | 'transferred'; id: string; actor: string; block: bigint }> = [];
        let to = latest;
        for (let i = 0; i < 12 && to >= floor && collected.length < 25; i += 1) {
          const from = to - chunk + 1n > floor ? to - chunk + 1n : floor;
          try {
            const part = await client.getLogs({ address: contracts.nft, event: transferEvent, fromBlock: from, toBlock: to });
            for (const log of part) {
              const fromAddr = (log.args.from ?? '').toLowerCase();
              const toAddr = (log.args.to ?? '').toLowerCase();
              const id = log.args.tokenId?.toString() ?? '?';
              const kind = fromAddr === zeroAddress ? 'forged' : toAddr === zeroAddress ? 'redeemed' : 'transferred';
              collected.push({ key: `${log.blockNumber}-${log.logIndex}`, kind, id, actor: kind === 'redeemed' ? fromAddr : toAddr, block: log.blockNumber ?? 0n });
            }
          } catch {
            // skip chunks the RPC rejects
          }
          if (from === floor) break;
          to = from - 1n;
        }
        const parsed = collected.sort((a, b) => Number(b.block - a.block)).slice(0, 25);
        if (!cancelled) {
          setEvents(parsed);
          setState('ready');
        }
      } catch {
        if (!cancelled) setState('error');
      }
    }

    load().catch(() => {
      if (!cancelled) setState('error');
    });
    return () => {
      cancelled = true;
    };
  }, [publicClient, refreshKey]);

  if (state === 'loading') return <p className="empty-state">loading recent crystal activity...</p>;
  if (state === 'error') return <p className="empty-state">activity feed unavailable on this rpc.</p>;
  if (events.length === 0) return <p className="empty-state">no crystal activity yet. forge the first one.</p>;

  return (
    <div className="activity-feed">
      {events.map((e) => (
        <a key={e.key} className="activity-row" href={`${explorer}/token/${contracts.nft}?a=${e.id}`} target="_blank" rel="noreferrer">
          <span className={`activity-tag ${e.kind}`}>{e.kind}</span>
          <strong>crystal #{e.id}</strong>
          <code>{e.actor.slice(0, 6)}…{e.actor.slice(-4)}</code>
        </a>
      ))}
    </div>
  );
}

function DocsPanel() {
  return (
    <div className="docs-panel">
      <section>
        <h3>B20 primitive</h3>
        <p>BBITS is a native Base B20 asset and the only economic unit in the system. The ERC-721 is a representation layer: one whole B20 unit can be converted into one crystal NFT, and one live crystal NFT can be converted back into one whole B20 unit.</p>
      </section>
      <section>
        <h3>bonding curve</h3>
        <p>Users enter with ETH through the curve. Price does not rise with time; it rises only when net public demand pushes outstanding primitive units into higher supply bands. Selling burns B20 units and pays ETH from the curve reserve.</p>
      </section>
      <section>
        <h3>commit-reveal forging</h3>
        <p>Forging happens in two transactions. Commit escrows your B20 and locks the trait seed to the hash of the commit block — a value nobody can know at commit time. Reveal (in any later block within 256) mints the crystal. If you miss the window, reclaim returns your escrowed B20.</p>
      </section>
      <section>
        <h3>NFT representation</h3>
        <p>Each crystal is generated fully onchain as SVG from a seed fixed at forge time. Traits are formation properties: Cut shapes the silhouette, Beryl Color and Clarity set the palette, Facet Pattern and Inclusion paint the interior, Background sets the field, and a rare Mythic touch adds gold edges. Every trait is read straight from the contract.</p>
      </section>
      <section>
        <h3>1:1 invariant</h3>
        <p>A crystal exists only while a primitive unit is represented as an NFT. Redeeming burns that NFT and restores the B20 unit. Forging again creates a brand-new NFT with a new id and traits; scarcity comes from holders choosing to keep units in NFT form.</p>
      </section>
      <section>
        <h3>fees and risk</h3>
        <p>Buy trades send 8% to treasury. Sell payout is 92% of the active band price, so an immediate buy/sell round trip has about a 16% spread before gas. Forge and redeem have no protocol fee. There is no guaranteed ETH floor for NFTs.</p>
      </section>
      <section>
        <h3>immutable core</h3>
        <p>Curve, Forge, and NFT are normal contracts with no app upgrade role. Treasury can pause Curve trading and rescue only excess Curve assets; the native B20 admin remains the residual trust boundary.</p>
      </section>
    </div>
  );
}

function CurveGraph(props: { outstanding?: bigint; publicCap?: bigint; quoteBuy?: bigint; quoteSell?: bigint; tradeUnits: bigint; tradeSide: TradeSide }) {
  const svgRef = useRef<SVGSVGElement>(null);
  const [hoverUnits, setHoverUnits] = useState<number | null>(null);

  const maxUnits = Number(props.publicCap ?? 10000n);
  const current = Number(props.outstanding ?? 0n);
  const tradeDelta = Number(props.tradeUnits);
  const projected = Math.max(0, Math.min(maxUnits, props.tradeSide === 'buy' ? current + tradeDelta : current - tradeDelta));
  const activeBand = curveBands[bandIndexForUnits(current)];
  const progress = Math.min(100, (current / maxUnits) * 100);
  const projectedProgress = Math.min(100, (projected / maxUnits) * 100);
  const hasSwap = tradeDelta > 0 && projected !== current;

  const VB = { w: 900, h: 320 };
  const frame = { left: 70, top: 26, width: 800, height: 232 };
  const chartBottom = frame.top + frame.height;
  const chartRight = frame.left + frame.width;
  const maxPrice = 0.0034;
  const x = (u: number) => frame.left + (u / maxUnits) * frame.width;
  const y = (p: number) => frame.top + frame.height - (p / maxPrice) * frame.height;

  const stepPts: Array<{ x: number; y: number }> = [];
  curveBands.forEach((band, i) => {
    const start = i === 0 ? 0 : curveBands[i - 1].end;
    stepPts.push({ x: x(start), y: y(band.price) });
    stepPts.push({ x: x(band.end), y: y(band.price) });
  });
  const stepLine = stepPts.map((p, i) => `${i === 0 ? 'M' : 'L'} ${p.x.toFixed(1)} ${p.y.toFixed(1)}`).join(' ');
  const stepArea = `${stepLine} L ${chartRight.toFixed(1)} ${chartBottom} L ${frame.left} ${chartBottom} Z`;

  const priceAt = (u: number) => curveBands[bandIndexForUnits(u)].price;
  const activeStart = (() => {
    const i = bandIndexForUnits(current);
    return i === 0 ? 0 : curveBands[i - 1].end;
  })();
  const activeEnd = curveBands[bandIndexForUnits(current)].end;

  function onMove(e: ReactMouseEvent<SVGSVGElement>) {
    const svg = svgRef.current;
    if (!svg) return;
    const rect = svg.getBoundingClientRect();
    const vx = ((e.clientX - rect.left) / rect.width) * VB.w;
    const u = Math.round(Math.max(0, Math.min(maxUnits, ((vx - frame.left) / frame.width) * maxUnits)));
    setHoverUnits(u);
  }

  const hoverPrice = hoverUnits === null ? null : priceAt(hoverUnits);
  const hoverX = hoverUnits === null ? 0 : x(hoverUnits);
  const tipW = 148;
  const tipX = Math.min(Math.max(hoverX - tipW / 2, frame.left), chartRight - tipW);

  return (
    <div className="curve-card">
      <div className="curve-head">
        <div>
          <span>bonding curve</span>
          <strong>true step pricing</strong>
        </div>
        <strong>{current.toLocaleString()} / {maxUnits.toLocaleString()} units</strong>
      </div>

      <svg
        ref={svgRef}
        viewBox={`0 0 ${VB.w} ${VB.h}`}
        role="img"
        className="curve-svg"
        aria-label={`bonding curve. current ${current} units at ${bandPrice(activeBand.price)} eth. hover to inspect price at any demand level.`}
        onMouseMove={onMove}
        onMouseLeave={() => setHoverUnits(null)}
      >
        <defs>
          <linearGradient id="curveFill" x1="0" x2="0" y1="0" y2="1">
            <stop offset="0%" stopColor="#0052ff" stopOpacity="0.20" />
            <stop offset="100%" stopColor="#0052ff" stopOpacity="0.01" />
          </linearGradient>
        </defs>

        {curveBands.map((band) => (
          <g key={`y-${band.price}`}>
            <line className="curve-grid" x1={frame.left} x2={chartRight} y1={y(band.price)} y2={y(band.price)} />
            <text className="curve-y-label" x={frame.left - 10} y={y(band.price) + 4} textAnchor="end">{bandPrice(band.price)}</text>
          </g>
        ))}

        <rect className="curve-band active" x={x(activeStart)} y={frame.top} width={x(activeEnd) - x(activeStart)} height={frame.height} />

        <path className="curve-step-area" d={stepArea} />
        <path className="curve-step-line" d={stepLine} />

        {hasSwap ? (
          <>
            <line className="curve-projected-line" x1={x(projected)} x2={x(projected)} y1={frame.top} y2={chartBottom} />
            <circle className="curve-projected-dot" cx={x(projected)} cy={y(priceAt(projected))} r="5" />
            <text
              className="curve-projected-label"
              x={Math.min(Math.max(x(projected), frame.left + 28), chartRight - 28)}
              y={y(priceAt(projected)) - 12}
              textAnchor="middle"
            >
              {props.tradeSide === 'buy' ? 'buy' : 'sell'} → {bandPrice(priceAt(projected))} eth
            </text>
          </>
        ) : null}

        <line className="curve-current-line" x1={x(current)} x2={x(current)} y1={frame.top - 6} y2={chartBottom} />
        <circle className="curve-current-dot" cx={x(current)} cy={y(activeBand.price)} r="5" />
        <text className="curve-now-label" x={Math.min(x(current) + 8, chartRight - 30)} y={frame.top + 2}>now</text>

        {hoverUnits !== null && hoverPrice !== null ? (
          <g pointerEvents="none">
            <line className="curve-hover-line" x1={hoverX} x2={hoverX} y1={frame.top} y2={chartBottom} />
            <circle className="curve-hover-dot" cx={hoverX} cy={y(hoverPrice)} r="4" />
            <g transform={`translate(${tipX.toFixed(1)}, ${frame.top + 6})`}>
              <rect className="curve-tip-box" width={tipW} height="58" rx="8" />
              <text className="curve-tip-title" x="12" y="21">{hoverUnits.toLocaleString()} units sold</text>
              <text className="curve-tip-row" x="12" y="39">buy {bandPrice(hoverPrice)} eth</text>
              <text className="curve-tip-row" x="12" y="52">sell {bandPrice(hoverPrice * 0.92)} eth</text>
            </g>
          </g>
        ) : null}

        <text className="curve-axis-title" x={frame.left} y={frame.top - 12}>price / token (eth)</text>
        <text className="curve-axis-title" x={chartRight} y={chartBottom + 26} textAnchor="end">units sold →</text>
      </svg>

      <div className="curve-meter" role="progressbar" aria-valuenow={Math.round(projectedProgress)} aria-valuemin={0} aria-valuemax={100}>
        <i className="meter-current" style={{ width: `${Math.min(progress, projectedProgress)}%` }} />
        {hasSwap ? (
          <i
            className={`meter-projected ${props.tradeSide}`}
            style={{ left: `${Math.min(progress, projectedProgress)}%`, width: `${Math.abs(projectedProgress - progress)}%` }}
          />
        ) : null}
      </div>
      <div className="curve-stats">
        <Readout label={hasSwap ? 'after swap' : 'progress'} value={`${(hasSwap ? projectedProgress : progress).toFixed(1)}%`} />
        <Readout label="buy quote" value={`${eth(props.quoteBuy)} eth`} />
        <Readout label="sell quote" value={`${eth(props.quoteSell)} eth`} />
      </div>
      <p className="curve-note">Price is a true step function — it changes only when net demand crosses a band edge. Hover the chart to inspect any level.</p>
    </div>
  );
}

function AddressRow({ label, address }: { label: string; address: Address }) {
  return (
    <a className="address-row" href={`${explorer}/address/${address}`} target="_blank" rel="noreferrer">
      <span>{label}</span>
      <code>{address}</code>
    </a>
  );
}

function Crystal() {
  return <img className="hero-crystal-image" src="/beryl-crystal.svg" alt="pixel beryl crystal" />;
}
