import type { Address } from 'viem';
import { base, baseSepolia } from 'wagmi/chains';

const chainId = Number(import.meta.env.VITE_CHAIN_ID ?? 84532);

/** Active chain, selected by VITE_CHAIN_ID. Defaults to Base Sepolia. */
export const activeChain = chainId === base.id ? base : baseSepolia;

/** Optional RPC override; falls back to the chain's public default. */
export const rpcUrl: string | undefined = import.meta.env.VITE_RPC_URL || undefined;

/** Block explorer base URL for the active chain. */
export const explorer =
  activeChain.blockExplorers?.default.url ??
  (chainId === base.id ? 'https://basescan.org' : 'https://sepolia.basescan.org');

export const contracts = {
  chainId,
  b20: (import.meta.env.VITE_B20_TOKEN_ADDRESS ?? '0xb200000000000000000000A4708E1f0d024AAf5c') as Address,
  curve: (import.meta.env.VITE_CURVE_ADDRESS ?? '0xb08285f34e831C0B0dc35955A2e741FE63f1Ab7F') as Address,
  forge: (import.meta.env.VITE_FORGE_ADDRESS ?? '0xE99177822ae6B0D2D80A43F3dEcCfA9779D96543') as Address,
  nft: (import.meta.env.VITE_NFT_ADDRESS ?? '0xE918e9114D0c6131a04a606740827d6885Aad026') as Address,
  projectUri: import.meta.env.VITE_PROJECT_URI ?? 'https://berylbits.xyz',
  nftStartBlock: BigInt(import.meta.env.VITE_NFT_START_BLOCK ?? 43540154),
};
