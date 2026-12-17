#!/usr/bin/env bash
# run_server.sh <requests.jsonl> <out_prefix>
set -euo pipefail
H="/Users/sohaib/Desktop/APU/Semester 2/RMCE/final assignment/fyp-bench"
source ~/myenv/bin/activate
"$H/vendor/llama.cpp/build-mac/bin/llama-server" -m "$H/models/spike/Llama-3.2-1B-Instruct-Q4_K_M.gguf" -c 4096 --jinja -ngl 99 --port 8080 > "$2.log" 2>&1 &
PID=$!
caffeinate -i -w $PID &
trap 'kill $PID 2>/dev/null; wait $PID 2>/dev/null || true' EXIT
for i in $(seq 1 120); do
  curl -sf http://127.0.0.1:8080/health >/dev/null && break
  sleep 1
done
python3 /tmp/fyp_parity_scripts/server_client.py "$1" "$2"
