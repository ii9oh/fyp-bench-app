"""POST every request body to a running llama-server sequentially.

Usage: server_client.py <requests.jsonl> <out_prefix> [port]
Writes <out_prefix>.prompts.jsonl ({item_id, status, response:{prompt}}),
<out_prefix>.chat.jsonl ({item_id, status, wall_ms, response}), <out_prefix>.props.json.
"""
import json, sys, time, requests

reqs_path, prefix = sys.argv[1], sys.argv[2]
port = int(sys.argv[3]) if len(sys.argv) > 3 else 8080
base = f"http://127.0.0.1:{port}"
items = [json.loads(l) for l in open(reqs_path, encoding="utf-8") if l.strip()]

with open(prefix + ".props.json", "w") as f:
    json.dump(requests.get(base + "/props").json(), f, indent=1)

with open(prefix + ".prompts.jsonl", "w", encoding="utf-8") as f:
    for it in items:
        r = requests.post(base + "/apply-template", json=it["body"])
        f.write(json.dumps({"item_id": it["item_id"], "status": r.status_code, "response": r.json()}, ensure_ascii=False) + "\n")

with open(prefix + ".chat.jsonl", "w", encoding="utf-8") as f:
    for i, it in enumerate(items):
        t0 = time.perf_counter()
        r = requests.post(base + "/v1/chat/completions", json=it["body"])
        wall = (time.perf_counter() - t0) * 1000
        f.write(json.dumps({"item_id": it["item_id"], "status": r.status_code, "wall_ms": round(wall, 1), "response": r.json()}, ensure_ascii=False) + "\n")
        f.flush()
        print(f"{i+1}/{len(items)} {it['item_id']} {r.status_code} {wall:.0f} ms", flush=True)
