import type { Address } from 'viem';
import { base, baseSepolia } from 'wagmi/chains';

const chainId = Number(import.meta.env.VITE_CHAIN_ID ?? base.id);

/** Active chain, selected by VITE_CHAIN_ID. Defaults to Base mainnet. */
export const activeChain =
  chainId === base.id ? base : chainId === baseSepolia.id ? baseSepolia : failUnsupportedChain(chainId);

/** Optional RPC override; falls back to the chain's public default. */
export const rpcUrl: string | undefined = import.meta.env.VITE_RPC_URL || undefined;

/** Block explorer base URL for the active chain. */
export const explorer =
  activeChain.blockExplorers?.default.url ??
  (chainId === base.id ? 'https://basescan.org' : 'https://sepolia.basescan.org');

function requireAddress(name: string, value: string | undefined): Address {
  if (!value || !/^0x[0-9a-fA-F]{40}$/.test(value)) {
    throw new ConfigMissingError(name);
  }
  return value as Address;
}

/** Thrown from module load when a required VITE_*_ADDRESS env is missing or malformed. */
export class ConfigMissingError extends Error {
  readonly variable: string;
  constructor(variable: string) {
    super(
      `${variable} is not set. Copy .env.example → .env.local and fill in the immutable deploy addresses before running.`,
    );
    this.name = 'ConfigMissingError';
    this.variable = variable;
  }
}

class ConfigUnsupportedChainError extends Error {
  constructor(chainId: number) {
    super(`Unsupported VITE_CHAIN_ID ${chainId}. Use ${base.id} for Base mainnet or ${baseSepolia.id} for Base Sepolia.`);
    this.name = 'ConfigUnsupportedChainError';
  }
}

function failUnsupportedChain(chainId: number): never {
  throw new ConfigUnsupportedChainError(chainId);
}

export const contracts = {
  chainId,
  b20: requireAddress('VITE_B20_TOKEN_ADDRESS', import.meta.env.VITE_B20_TOKEN_ADDRESS),
  curve: requireAddress('VITE_CURVE_ADDRESS', import.meta.env.VITE_CURVE_ADDRESS),
  forge: requireAddress('VITE_FORGE_ADDRESS', import.meta.env.VITE_FORGE_ADDRESS),
  nft: requireAddress('VITE_NFT_ADDRESS', import.meta.env.VITE_NFT_ADDRESS),
  projectUri: import.meta.env.VITE_PROJECT_URI ?? 'https://berylbits.xyz',
  nftStartBlock: BigInt(import.meta.env.VITE_NFT_START_BLOCK ?? 0),
};
