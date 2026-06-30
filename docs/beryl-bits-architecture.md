# Beryl Bits Architecture

## Active Design

Beryl Bits is deployed as a native Base B20 asset plus three UUPS proxies:

| Component | Responsibility |
|---|---|
| Native B20 | Fungible BBITS unit, capped at `10,000e18`. |
| `BerylBitsB20CurveUpgradeable` | Buy/sell curve, treasury fee, ETH reserve accounting, rescue limits. |
| `BerylBitsB20ForgeUpgradeable` | Burns/mints B20 around NFT forge, redeem, and redeem-and-sell. |
| `BerylBitsB20NFTUpgradeable` | ERC-721 ownership, live supply cap, onchain metadata and SVG. |

The current Base Sepolia deployment was broadcast from this repository state, including the restored seed-based traits, visible 1:1 trait rendering, and defensive validation checks.

Removed from the active architecture:

- Direct team allocation.
- Team sell lock.
- Per-wallet buy cap.
- Team vesting contract.
- Legacy non-upgradeable curve/forge/NFT contracts.
- Historical upgrade/redeploy scripts for old proxy layouts.

## Contract Links

| Network | Base Sepolia |
|---|---|
| B20 | `0xb200000000000000000000A4708E1f0d024AAf5c` |
| Curve proxy | `0xb08285f34e831C0B0dc35955A2e741FE63f1Ab7F` |
| Forge proxy | `0xE99177822ae6B0D2D80A43F3dEcCfA9779D96543` |
| NFT proxy | `0xE918e9114D0c6131a04a606740827d6885Aad026` |
| Curve impl | `0xd1B5558433f359168663B36685a04BFF534202Ce` |
| Forge impl | `0x07b1cdab18e8ac0502c4fDF48120f62Cd60741d9` |
| NFT impl | `0x364715d3572cFDdf8E0EB080715F5c140D2d344d` |

## Curve

`PUBLIC_UNITS = 10,000`.

| Ceiling | Buy price |
|---:|---:|
| `1,250` | `0.0005 ETH` |
| `2,500` | `0.00065 ETH` |
| `3,750` | `0.00085 ETH` |
| `5,000` | `0.0011 ETH` |
| `6,250` | `0.0014 ETH` |
| `7,500` | `0.0018 ETH` |
| `8,750` | `0.0023 ETH` |
| `10,000` | `0.003 ETH` |

Buy fee is `800 bps`; sell payout is `9200 bps`. `rescueExcessETH` can only withdraw ETH above `curveLiability()`.

## Forge

- `forge(quantity)` transfers and burns `quantity` BBITS, then mints `quantity` NFTs.
- `redeem(tokenIds)` burns NFTs and mints BBITS back.
- `redeemAndSell(tokenIds, minPayout)` burns NFTs, mints BBITS to forge, approves the curve, then sells to the caller.

## NFT

The NFT contract tracks `totalMinted` and `liveSupply`. The cap uses live supply, so redeemed/burned NFTs free capacity for future forge activity. SVG and JSON metadata are generated onchain from `tokenSeed[tokenId]`.

`traitSet(tokenId)`, `tokenURI(tokenId)`, and `imageSVG(tokenId)` require the token to exist. Burned or nonexistent token ids revert rather than returning traits from an empty seed.

Trait rendering is intentionally one-to-one with metadata:

| Trait | Rendering responsibility |
|---|---|
| Beryl Color | Crystal fill/shadow palette. |
| Cut | Per-row crystal bounds. |
| Facet Pattern | Interior facet pixels. |
| Inclusion | Interior inclusion pixels. |
| Clarity | Highlight pixels. |
| Background | Background color and field pattern. |
| Class | Outer frame. |
| Mythic / Radiant | Rare overlays and edge colors. |

## Roles

B20 mint/burn roles are granted only to curve and forge. Current testnet multisig/timelock env values point to the deployer address, so operational roles are deployer-held on Sepolia. Mainnet should move operational roles to the chosen Safe/timelock setup before public launch.

## Defensive Checks

- Curve, forge, and NFT initializers reject zero critical addresses.
- Curve rejects zero ETH payout/rescue recipients and zero ERC-20 rescue targets.
- Curve rescue still cannot withdraw the B20 asset or ETH needed for outstanding sell liability.

## Frontend

The frontend reads the active B20, curve, forge, and NFT addresses from env with Base Sepolia fallbacks. Buy quantity is limited only by remaining curve capacity. Sell quantity is limited by the connected wallet's BBITS balance.
