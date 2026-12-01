#!/usr/bin/env bash
# Suara Agen — deploy MockRegistry + SuaraAgen ke chain target (testnet/anvil).
#
# Pemakaian:
#   RPC_URL=https://bsc-testnet-rpc.publicnode.com ./script/deploy-testnet.sh
#   RPC_URL=http://127.0.0.1:8545 ./script/deploy-testnet.sh   # anvil lokal
#
# Private key deployer dibaca dari (urutan prioritas):
#   1. env DEPLOYER_PRIVATE_KEY
#   2. file .testnet/deployer.json (dibuat via `cast wallet new --json`, chmod 600)
# Key TIDAK pernah dicetak ke stdout.
#
# Env opsional:
#   HOLDER_ADDRESSES="0x...,0x..."  alamat tambahan yang diberi balance mock = 1
#   OUT_FILE=deployments.json       file output alamat + tx hash
set -euo pipefail

cd "$(dirname "$0")/.."
FORGE="${FORGE:-$HOME/.foundry/bin/forge}"
CAST="${CAST:-$HOME/.foundry/bin/cast}"
RPC_URL="${RPC_URL:-https://bsc-testnet-rpc.publicnode.com}"
OUT_FILE="${OUT_FILE:-deployments.json}"

if [ -z "${DEPLOYER_PRIVATE_KEY:-}" ]; then
  if [ -f .testnet/deployer.json ]; then
    DEPLOYER_PRIVATE_KEY=$(python3 -c "
import json
d = json.load(open('.testnet/deployer.json'))
print(d['data'][0]['private_key'])
")
  else
    echo "ERROR: DEPLOYER_PRIVATE_KEY tidak diset dan .testnet/deployer.json tidak ada." >&2
    exit 1
  fi
fi
DEPLOYER=$("$CAST" wallet address --private-key "$DEPLOYER_PRIVATE_KEY")
CHAIN_ID=$("$CAST" chain-id --rpc-url "$RPC_URL")
echo "RPC        : $RPC_URL"
echo "Chain ID   : $CHAIN_ID"
echo "Deployer   : $DEPLOYER"
echo "Saldo      : $("$CAST" balance "$DEPLOYER" --rpc-url "$RPC_URL") wei"

echo "== Deploy MockRegistry (testnet-only) =="
MOCK_OUT=$("$FORGE" create test/SuaraAgen.t.sol:MockRegistry \
  --rpc-url "$RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" --broadcast --json)
MOCK_ADDR=$(echo "$MOCK_OUT" | python3 -c "import json,sys; print(json.load(sys.stdin)['deployedTo'])")
MOCK_TX=$(echo "$MOCK_OUT" | python3 -c "import json,sys; print(json.load(sys.stdin)['transactionHash'])")
echo "MockRegistry: $MOCK_ADDR (tx $MOCK_TX)"

echo "== Deploy SuaraAgen =="
SUARA_OUT=$("$FORGE" create src/SuaraAgen.sol:SuaraAgen \
  --rpc-url "$RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" --broadcast --json \
  --constructor-args "$MOCK_ADDR")
SUARA_ADDR=$(echo "$SUARA_OUT" | python3 -c "import json,sys; print(json.load(sys.stdin)['deployedTo'])")
SUARA_TX=$(echo "$SUARA_OUT" | python3 -c "import json,sys; print(json.load(sys.stdin)['transactionHash'])")
echo "SuaraAgen   : $SUARA_ADDR (tx $SUARA_TX)"

echo "== Set balance mock = 1 untuk deployer + HOLDER_ADDRESSES =="
"$CAST" send "$MOCK_ADDR" "setBalance(address,uint256)" "$DEPLOYER" 1 \
  --rpc-url "$RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
echo "holder: $DEPLOYER"
if [ -n "${HOLDER_ADDRESSES:-}" ]; then
  IFS=',' read -ra HOLDERS <<< "$HOLDER_ADDRESSES"
  for H in "${HOLDERS[@]}"; do
    "$CAST" send "$MOCK_ADDR" "setBalance(address,uint256)" "$H" 1 \
      --rpc-url "$RPC_URL" --private-key "$DEPLOYER_PRIVATE_KEY" >/dev/null
    echo "holder: $H"
  done
fi

python3 - "$OUT_FILE" "$RPC_URL" "$CHAIN_ID" "$DEPLOYER" "$MOCK_ADDR" "$MOCK_TX" "$SUARA_ADDR" "$SUARA_TX" <<'PYEOF'
import json, sys
out, rpc, chain, dep, mock, mock_tx, suara, suara_tx = sys.argv[1:9]
data = {
    "rpcUrl": rpc,
    "chainId": int(chain),
    "deployer": dep,
    "mockRegistry": mock,
    "mockRegistryTx": mock_tx,
    "suaraAgen": suara,
    "suaraAgenTx": suara_tx,
}
with open(out, "w") as f:
    json.dump(data, f, indent=2)
print(f"Ditulis ke {out}")
PYEOF
echo "SELESAI"
