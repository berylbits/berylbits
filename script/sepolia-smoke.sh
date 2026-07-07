#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

set -a
source .env
set +a

RPC_URL="${RPC_URL:-${BASE_SEPOLIA_RPC_URL:-https://sepolia.base.org}}"
PRIVATE_KEY="${SEPOLIA_TEST_PRIVATE_KEY:-$DEPLOYER_PRIVATE_KEY}"
ACTOR="$DEPLOYER_ADDRESS"
ONE_UNIT="1000000000000000000"

send() {
  cast send --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" --confirmations 1 --timeout 120 "$@"
  sleep 2
}

call() {
  cast call --rpc-url "$RPC_URL" "$@"
}

uint_call() {
  call "$@" | awk '{ print $1 }'
}

field() {
  awk -v key="$1" '$1 == key { print $2 }'
}

tx_hash() {
  awk '
    $1 == "transactionHash" { print $2; found = 1 }
    /^0x[0-9a-fA-F]+$/ && length($1) == 66 { hash = $1 }
    END { if (found != 1 && hash != "") print hash }
  '
}

# Send commitForge and return the freshly minted commitmentId. The forge exposes
# `nextCommitmentId()` which increments monotonically, so the id created by our
# tx is simply the post-tx value.
commit_forge() {
  local quantity="$1"
  local tx
  tx="$(send "$FORGE_ADDRESS" 'commitForge(uint256)' "$quantity" | tx_hash)"
  local commitment_id
  commitment_id="$(uint_call "$FORGE_ADDRESS" 'nextCommitmentId()(uint256)')"
  echo "$tx $commitment_id"
}

# Wait for at least one new block after the commit before revealing.
wait_next_block() {
  local start
  start="$(cast block-number --rpc-url "$RPC_URL")"
  while :; do
    sleep 2
    local now
    now="$(cast block-number --rpc-url "$RPC_URL")"
    if [ "$now" -gt "$start" ]; then
      return
    fi
  done
}

echo "Beryl Bits Sepolia smoke"
echo "Actor: $ACTOR"
echo "B20: $B20_TOKEN_ADDRESS"
echo "Curve: $CURVE_ADDRESS"
echo "Forge: $FORGE_ADDRESS"
echo "NFT: $NFT_ADDRESS"

START_OUTSTANDING="$(uint_call "$CURVE_ADDRESS" 'marketOutstandingUnits()(uint256)')"
START_B20_SUPPLY="$(uint_call "$B20_TOKEN_ADDRESS" 'totalSupply()(uint256)')"
START_LIVE_SUPPLY="$(uint_call "$NFT_ADDRESS" 'liveSupply()(uint256)')"
START_TOTAL_MINTED="$(uint_call "$NFT_ADDRESS" 'totalMinted()(uint256)')"

echo "start.outstanding=$START_OUTSTANDING"
echo "start.b20TotalSupply=$START_B20_SUPPLY"
echo "start.nftLiveSupply=$START_LIVE_SUPPLY"
echo "start.nftTotalMinted=$START_TOTAL_MINTED"

# Flow 1: buy 1 → commit → reveal → redeemAndSell
BUY_ONE_COST="$(uint_call "$CURVE_ADDRESS" 'quoteBuy(uint256)(uint256)' 1)"
BUY_ONE_TX="$(send "$CURVE_ADDRESS" 'buy(uint256,uint256)' 1 "$BUY_ONE_COST" --value "$BUY_ONE_COST" | tx_hash)"
APPROVE_FORGE_ONE_TX="$(send "$B20_TOKEN_ADDRESS" 'approve(address,uint256)' "$FORGE_ADDRESS" "$ONE_UNIT" | tx_hash)"
read COMMIT_ONE_TX COMMITMENT_ONE_ID < <(commit_forge 1)
wait_next_block
REVEAL_ONE_TX="$(send "$FORGE_ADDRESS" 'reveal(uint256)' "$COMMITMENT_ONE_ID" | tx_hash)"
FIRST_TOKEN_ID="$((START_TOTAL_MINTED + 1))"
MIN_PAYOUT_ONE="$(uint_call "$CURVE_ADDRESS" 'quoteSell(uint256)(uint256)' 1)"
REDEEM_AND_SELL_TX="$(send "$FORGE_ADDRESS" 'redeemAndSell(uint256[],uint256)' "[$FIRST_TOKEN_ID]" "$MIN_PAYOUT_ONE" | tx_hash)"

# Flow 2: buy 2 → commit(2) → reveal → redeem one, sell one
BUY_TWO_COST="$(uint_call "$CURVE_ADDRESS" 'quoteBuy(uint256)(uint256)' 2)"
BUY_TWO_TX="$(send "$CURVE_ADDRESS" 'buy(uint256,uint256)' 2 "$BUY_TWO_COST" --value "$BUY_TWO_COST" | tx_hash)"
APPROVE_FORGE_TWO_TX="$(send "$B20_TOKEN_ADDRESS" 'approve(address,uint256)' "$FORGE_ADDRESS" "$((2 * ONE_UNIT))" | tx_hash)"
read COMMIT_TWO_TX COMMITMENT_TWO_ID < <(commit_forge 2)
wait_next_block
REVEAL_TWO_TX="$(send "$FORGE_ADDRESS" 'reveal(uint256)' "$COMMITMENT_TWO_ID" | tx_hash)"
SECOND_TOTAL_MINTED="$(uint_call "$NFT_ADDRESS" 'totalMinted()(uint256)')"
SECOND_FIRST_TOKEN_ID="$((SECOND_TOTAL_MINTED - 1))"
SECOND_SECOND_TOKEN_ID="$SECOND_TOTAL_MINTED"
REDEEM_ONE_TX="$(send "$FORGE_ADDRESS" 'redeem(uint256[])' "[$SECOND_FIRST_TOKEN_ID]" | tx_hash)"
APPROVE_CURVE_TX="$(send "$B20_TOKEN_ADDRESS" 'approve(address,uint256)' "$CURVE_ADDRESS" "$ONE_UNIT" | tx_hash)"
MIN_PAYOUT_TWO="$(uint_call "$CURVE_ADDRESS" 'quoteSell(uint256)(uint256)' 1)"
SELL_ONE_TX="$(send "$CURVE_ADDRESS" 'sell(uint256,uint256)' 1 "$MIN_PAYOUT_TWO" | tx_hash)"

END_OUTSTANDING="$(uint_call "$CURVE_ADDRESS" 'marketOutstandingUnits()(uint256)')"
END_B20_SUPPLY="$(uint_call "$B20_TOKEN_ADDRESS" 'totalSupply()(uint256)')"
END_ACTOR_B20="$(uint_call "$B20_TOKEN_ADDRESS" 'balanceOf(address)(uint256)' "$ACTOR")"
END_ACTOR_NFT="$(uint_call "$NFT_ADDRESS" 'balanceOf(address)(uint256)' "$ACTOR")"
END_LIVE_SUPPLY="$(uint_call "$NFT_ADDRESS" 'liveSupply()(uint256)')"
END_TOTAL_MINTED="$(uint_call "$NFT_ADDRESS" 'totalMinted()(uint256)')"
END_COMMITTED="$(uint_call "$FORGE_ADDRESS" 'totalCommittedUnits()(uint256)')"
END_CURVE_ETH="$(cast balance --rpc-url "$RPC_URL" "$CURVE_ADDRESS")"

cat <<EOF
flow1.buy=$BUY_ONE_TX
flow1.approveForge=$APPROVE_FORGE_ONE_TX
flow1.commit=$COMMIT_ONE_TX
flow1.commitmentId=$COMMITMENT_ONE_ID
flow1.reveal=$REVEAL_ONE_TX
flow1.redeemAndSell=$REDEEM_AND_SELL_TX
flow1.tokenId=$FIRST_TOKEN_ID
flow1.buyCost=$BUY_ONE_COST
flow1.minPayout=$MIN_PAYOUT_ONE
flow2.buy=$BUY_TWO_TX
flow2.approveForge=$APPROVE_FORGE_TWO_TX
flow2.commit=$COMMIT_TWO_TX
flow2.commitmentId=$COMMITMENT_TWO_ID
flow2.reveal=$REVEAL_TWO_TX
flow2.redeem=$REDEEM_ONE_TX
flow2.approveCurve=$APPROVE_CURVE_TX
flow2.sell=$SELL_ONE_TX
flow2.tokenIds=$SECOND_FIRST_TOKEN_ID,$SECOND_SECOND_TOKEN_ID
flow2.buyCost=$BUY_TWO_COST
flow2.minPayout=$MIN_PAYOUT_TWO
end.outstanding=$END_OUTSTANDING
end.b20TotalSupply=$END_B20_SUPPLY
end.actorB20Balance=$END_ACTOR_B20
end.actorNftBalance=$END_ACTOR_NFT
end.nftLiveSupply=$END_LIVE_SUPPLY
end.nftTotalMinted=$END_TOTAL_MINTED
end.forgeCommitted=$END_COMMITTED
end.curveEthBalance=$END_CURVE_ETH
EOF
