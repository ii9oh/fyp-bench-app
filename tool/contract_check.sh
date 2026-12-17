#!/usr/bin/env bash
# The Mac <-> phone contract, end to end on the host (docs/STATUS.md):
#   [--regen] HARNESS export_requests.py + make_plan.py -> test/fixtures/contract
#   flutter test test/contract (NotifierBench writes rows + meta from the fixtures)
#   HARNESS bench/ingest_app.py -> bench/summarize.py on what the app wrote.
#
# Usage: tool/contract_check.sh [--regen]
#   HARNESS=<path to fyp-bench>  (default: the FYP harness on the Desktop)
#   PY=<python with datasets/pyyaml>  (default: ~/myenv/bin/python3)
set -euo pipefail

cd "$(dirname "$0")/.."
APP=$(pwd)
HARNESS="${HARNESS:-$HOME/Desktop/APU/Semester 2/RMCE/final assignment/fyp-bench}"
PY="${PY:-$HOME/myenv/bin/python3}"
FIX="$APP/test/fixtures/contract"
WORK=$(mktemp -d /tmp/fyp_contract.XXXXXX)
RUN_ID=20261020-090000-android-llama-3.2-1b-instruct-Q4_K_M

step() { printf '\n== %s\n' "$1"; }

if [ "${1:-}" = "--regen" ]; then
  step 'regenerate fixtures from HARNESS'
  (
    cd "$HARNESS"
    "$PY" -m bench.export_requests --benchmarks gsm8k mmlu --limit 1 \
      --out "$FIX/requests/contract2.jsonl"
    "$PY" -m bench.export_requests --limit 3 --out "$FIX/requests/smoke30.jsonl"
    "$PY" scripts/make_plan.py --plan-id contract-2026-10-20 \
      --requests contract2.jsonl --requests-dir "$FIX/requests" \
      --receiver-url http://127.0.0.1:8765/upload \
      --receiver-token contract-fixture-token --out "$FIX/plan.json" \
      --job llama-3.2-1b-instruct Q4_K_M 4 models/spike/Llama-3.2-1B-Instruct-Q4_K_M.gguf
  )
  # engine_responses.jsonl is recorded engine output (docs/PARITY.md); it is
  # keyed by item_id, so new item ids in contract2.jsonl make the test fail.
fi

step 'flutter test test/contract'
flutter test test/contract --dart-define=FYP_CONTRACT_OUT="$WORK/out"

step 'HARNESS bench/ingest_app.py'
(cd "$HARNESS" && "$PY" -m bench.ingest_app "$WORK/out/$RUN_ID.jsonl" \
  --requests-dir "$FIX/requests" --out-dir "$WORK/raw")

step 'HARNESS bench/summarize.py'
(cd "$HARNESS" && "$PY" -m bench.summarize "$WORK/raw/$RUN_ID.jsonl")

printf '\n== contract green (work dir %s)\n' "$WORK"
