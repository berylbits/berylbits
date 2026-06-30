#!/usr/bin/env bash
set -euo pipefail

RPC_URL="${BASE_MAINNET_RPC_URL:-https://mainnet.base.org}"
REGISTRY="0x8453000000000000000000000000000000000001"
FEATURE="$(base-cast keccak "base.b20_asset")"

ACTIVE="$(base-cast call "$REGISTRY" "isActivated(bytes32)(bool)" "$FEATURE" --rpc-url "$RPC_URL")"

echo "base.b20_asset=$ACTIVE"

if [[ "$ACTIVE" != "true" ]]; then
  echo "Base mainnet B20 asset activation is not live. Do not broadcast mainnet deploys." >&2
  exit 1
fi
