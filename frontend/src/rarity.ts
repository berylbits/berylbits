// Rarity distributions derived directly from BerylBitsB20NFT.sol `_pickTrait` cutoff arrays.
// Kept in sync manually — if contract cutoffs move, update the tables and note it in tests.

export type RaritySlice = { name: string; percent: number };

export const berylColor: RaritySlice[] = [
  { name: 'Aquamarine', percent: 34 },
  { name: 'Emerald', percent: 24 },
  { name: 'Heliodor', percent: 18 },
  { name: 'Morganite', percent: 13 },
  { name: 'Goshenite', percent: 8 },
  { name: 'Red Beryl', percent: 3 },
];

export const cut: RaritySlice[] = [
  { name: 'Hex', percent: 34 },
  { name: 'Prism', percent: 24 },
  { name: 'Shard', percent: 18 },
  { name: 'Step', percent: 14 },
  { name: 'Needle', percent: 8 },
  { name: 'Royal', percent: 2 },
];

export const facetPattern: RaritySlice[] = [
  { name: 'Plain', percent: 30 },
  { name: 'Cross', percent: 24 },
  { name: 'Crown', percent: 21 },
  { name: 'Deep', percent: 15 },
  { name: 'Star', percent: 8 },
  { name: 'Mythic', percent: 2 },
];

export const inclusion: RaritySlice[] = [
  { name: 'None', percent: 40 },
  { name: 'Vein', percent: 26 },
  { name: 'Bubble', percent: 18 },
  { name: 'Rutiled', percent: 10 },
  { name: 'Core', percent: 5 },
  { name: 'Ancient', percent: 1 },
];

export const clarity: RaritySlice[] = [
  { name: 'Clear', percent: 42 },
  { name: 'Bright', percent: 26 },
  { name: 'Glass', percent: 18 },
  { name: 'Prismatic', percent: 10 },
  { name: 'Flawless', percent: 3 },
  { name: 'Singular', percent: 1 },
];

export const background: RaritySlice[] = [
  { name: 'Base Grid', percent: 32 },
  { name: 'Deep Blue', percent: 24 },
  { name: 'Vault', percent: 18 },
  { name: 'Signal', percent: 14 },
  { name: 'Night', percent: 8 },
  { name: 'Abyss', percent: 4 },
];

export type TraitDimension =
  | 'berylColor'
  | 'cut'
  | 'facetPattern'
  | 'inclusion'
  | 'clarity'
  | 'backgroundName';

export const dimensionLabels: Record<TraitDimension, string> = {
  berylColor: 'Beryl',
  cut: 'Cut',
  facetPattern: 'Facet',
  inclusion: 'Inclusion',
  clarity: 'Clarity',
  backgroundName: 'Background',
};

const tables: Record<TraitDimension, RaritySlice[]> = {
  berylColor,
  cut,
  facetPattern,
  inclusion,
  clarity,
  backgroundName: background,
};

export function rarityFor(dimension: TraitDimension, value: string): number | undefined {
  return tables[dimension].find((slice) => slice.name === value)?.percent;
}

// Class is deterministic from tokenId, not a random roll.
export function classDistribution(tokenId: bigint): { name: string; note: string } {
  if (tokenId <= 200n) return { name: 'Founder Bit', note: 'tokenId ≤ 200 (2%)' };
  if (((tokenId - 1n) % 500n) < 20n) return { name: 'Signal Bit', note: '20 of every 500 (4%)' };
  return { name: 'Standard Bit', note: 'rest (94%)' };
}

// From NFT.sol `_traitsFromSeed`: mythic = seed % 100 == 0 (1%), radiant = seed % 1000 == 0 (0.1%).
export const MYTHIC_PERCENT = 1;
export const RADIANT_PERCENT = 0.1;
