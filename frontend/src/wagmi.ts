import { getDefaultConfig } from '@rainbow-me/rainbowkit';
import { fallback, http } from 'wagmi';
import { base } from 'wagmi/chains';
import { activeChain, rpcUrl } from './config';

export const walletConnectProjectId =
  import.meta.env.VITE_RAINBOW_PROJECT_ID ??
  import.meta.env.VITE_WALLETCONNECT_PROJECT_ID ??
  'BERYL_BITS_WALLETCONNECT_PROJECT_ID';

// Public fallback endpoints, used only when no dedicated VITE_RPC_URL is configured.
// A single public endpoint (e.g. the chain default) can time out under load or regionally,
// which leaves the whole UI unable to read chain state. fallback() rotates to the next
// transport on error/timeout so reads keep working. For production launch, still set
// VITE_RPC_URL to a dedicated/paid provider — public endpoints are best-effort only.
const publicEndpoints =
  activeChain.id === base.id
    ? ['https://base-rpc.publicnode.com', 'https://mainnet.base.org']
    : ['https://base-sepolia-rpc.publicnode.com', 'https://sepolia.base.org'];

const transport = rpcUrl
  ? fallback([http(rpcUrl), ...publicEndpoints.map((url) => http(url))])
  : fallback(publicEndpoints.map((url) => http(url)));

export const wagmiConfig = getDefaultConfig({
  appName: 'Beryl Bits',
  projectId: walletConnectProjectId,
  chains: [activeChain],
  // 6s polling keeps the UI responsive without hammering a shared/public RPC endpoint
  // under concurrent load — Base blocks land ~2s apart, so this is a couple blocks of lag.
  pollingInterval: 6_000,
  transports: {
    [activeChain.id]: transport,
  },
});
