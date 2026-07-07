export const erc20Abi = [
  { type: 'function', name: 'balanceOf', stateMutability: 'view', inputs: [{ name: 'account', type: 'address' }], outputs: [{ type: 'uint256' }] },
  { type: 'function', name: 'allowance', stateMutability: 'view', inputs: [{ name: 'owner', type: 'address' }, { name: 'spender', type: 'address' }], outputs: [{ type: 'uint256' }] },
  { type: 'function', name: 'approve', stateMutability: 'nonpayable', inputs: [{ name: 'spender', type: 'address' }, { name: 'amount', type: 'uint256' }], outputs: [{ type: 'bool' }] },
  { type: 'function', name: 'totalSupply', stateMutability: 'view', inputs: [], outputs: [{ type: 'uint256' }] },
] as const;

export const curveAbi = [
  { type: 'function', name: 'quoteBuy', stateMutability: 'view', inputs: [{ name: 'unitCount', type: 'uint256' }], outputs: [{ type: 'uint256' }] },
  { type: 'function', name: 'quoteSell', stateMutability: 'view', inputs: [{ name: 'unitCount', type: 'uint256' }], outputs: [{ type: 'uint256' }] },
  { type: 'function', name: 'buy', stateMutability: 'payable', inputs: [{ name: 'unitCount', type: 'uint256' }, { name: 'maxCost', type: 'uint256' }], outputs: [] },
  { type: 'function', name: 'sell', stateMutability: 'nonpayable', inputs: [{ name: 'unitCount', type: 'uint256' }, { name: 'minPayout', type: 'uint256' }], outputs: [] },
  { type: 'function', name: 'marketOutstandingUnits', stateMutability: 'view', inputs: [], outputs: [{ type: 'uint256' }] },
  { type: 'function', name: 'tradingPaused', stateMutability: 'view', inputs: [], outputs: [{ type: 'bool' }] },
  { type: 'function', name: 'PUBLIC_UNITS', stateMutability: 'view', inputs: [], outputs: [{ type: 'uint256' }] },
  { type: 'function', name: 'BUY_FEE_BPS', stateMutability: 'view', inputs: [], outputs: [{ type: 'uint256' }] },
  { type: 'function', name: 'SELL_PAYOUT_BPS', stateMutability: 'view', inputs: [], outputs: [{ type: 'uint256' }] },
] as const;

export const forgeAbi = [
  { type: 'function', name: 'MAX_COMMIT_QUANTITY', stateMutability: 'view', inputs: [], outputs: [{ type: 'uint256' }] },
  {
    type: 'function',
    name: 'commitForge',
    stateMutability: 'nonpayable',
    inputs: [{ name: 'quantity', type: 'uint256' }],
    outputs: [{ name: 'commitmentId', type: 'uint256' }],
  },
  {
    type: 'function',
    name: 'reveal',
    stateMutability: 'nonpayable',
    inputs: [{ name: 'commitmentId', type: 'uint256' }],
    outputs: [{ name: 'firstTokenId', type: 'uint256' }],
  },
  {
    type: 'function',
    name: 'reclaim',
    stateMutability: 'nonpayable',
    inputs: [{ name: 'commitmentId', type: 'uint256' }],
    outputs: [],
  },
  {
    type: 'function',
    name: 'commitments',
    stateMutability: 'view',
    inputs: [{ name: 'commitmentId', type: 'uint256' }],
    outputs: [
      { name: 'user', type: 'address' },
      { name: 'quantity', type: 'uint96' },
      { name: 'commitBlock', type: 'uint256' },
      { name: 'settled', type: 'bool' },
    ],
  },
  { type: 'function', name: 'nextCommitmentId', stateMutability: 'view', inputs: [], outputs: [{ type: 'uint256' }] },
  { type: 'function', name: 'totalCommittedUnits', stateMutability: 'view', inputs: [], outputs: [{ type: 'uint256' }] },
  { type: 'function', name: 'redeem', stateMutability: 'nonpayable', inputs: [{ name: 'tokenIds', type: 'uint256[]' }], outputs: [] },
  { type: 'function', name: 'redeemAndSell', stateMutability: 'nonpayable', inputs: [{ name: 'tokenIds', type: 'uint256[]' }, { name: 'minPayout', type: 'uint256' }], outputs: [] },
  {
    type: 'event',
    name: 'ForgeCommitted',
    inputs: [
      { name: 'commitmentId', type: 'uint256', indexed: true },
      { name: 'user', type: 'address', indexed: true },
      { name: 'quantity', type: 'uint256', indexed: false },
      { name: 'commitBlock', type: 'uint256', indexed: false },
    ],
  },
] as const;

export const nftAbi = [
  { type: 'function', name: 'balanceOf', stateMutability: 'view', inputs: [{ name: 'owner', type: 'address' }], outputs: [{ type: 'uint256' }] },
  { type: 'function', name: 'ownerOf', stateMutability: 'view', inputs: [{ name: 'tokenId', type: 'uint256' }], outputs: [{ type: 'address' }] },
  { type: 'function', name: 'tokenURI', stateMutability: 'view', inputs: [{ name: 'tokenId', type: 'uint256' }], outputs: [{ type: 'string' }] },
  { type: 'function', name: 'imageSVG', stateMutability: 'view', inputs: [{ name: 'tokenId', type: 'uint256' }], outputs: [{ type: 'string' }] },
  { type: 'function', name: 'liveSupply', stateMutability: 'view', inputs: [], outputs: [{ type: 'uint256' }] },
  { type: 'function', name: 'totalMinted', stateMutability: 'view', inputs: [], outputs: [{ type: 'uint256' }] },
  {
    type: 'function',
    name: 'traitSet',
    stateMutability: 'view',
    inputs: [{ name: 'tokenId', type: 'uint256' }],
    outputs: [
      {
        type: 'tuple',
        components: [
          { name: 'berylColor', type: 'string' },
          { name: 'cut', type: 'string' },
          { name: 'facetPattern', type: 'string' },
          { name: 'inclusion', type: 'string' },
          { name: 'clarity', type: 'string' },
          { name: 'backgroundName', type: 'string' },
          { name: 'className', type: 'string' },
          { name: 'mythic', type: 'bool' },
          { name: 'radiant', type: 'bool' },
        ],
      },
    ],
  },
] as const;
