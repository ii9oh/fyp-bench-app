"""Deeper parity checks beyond bench/parity.py.

Usage: python compare_deep.py <server.chat.jsonl> <engine.chat.jsonl> <server.prompts.jsonl> <engine.prompts.jsonl>
Checks: prompts byte-identical; status; full `choices` array (content, reasoning_content,
finish_reason, role, ...); usage; timings.prompt_n / predicted_n / cache_n; response key set.
"""
import json
import sys


def load(p):
    return {r["item_id"]: r for r in (json.loads(l) for l in open(p, encoding="utf-8") if l.strip())}


def main():
    sc, ec, sp, ep = map(load, sys.argv[1:5])
    n = len(sc)
    assert sc.keys() == ec.keys() == sp.keys() == ep.keys(), "item sets differ"
    fails = {k: 0 for k in ("prompt", "status", "choices", "usage", "timings_counts", "keys", "model", "fingerprint")}
    finish = {}
    for k in sc:
        a, b = sc[k], ec[k]
        if sp[k]["response"]["prompt"].encode() != ep[k]["response"]["prompt"].encode():
            fails["prompt"] += 1
            print("PROMPT DIFF", k)
        ra, rb = a["response"], b["response"]
        if a["status"] != b["status"]:
            fails["status"] += 1
        if ra.get("choices") != rb.get("choices"):
            fails["choices"] += 1
            print("CHOICES DIFF", k)
        if ra.get("usage") != rb.get("usage"):
            fails["usage"] += 1
            print("USAGE DIFF", k, ra.get("usage"), rb.get("usage"))
        ta, tb = ra.get("timings", {}), rb.get("timings", {})
        if [ta.get(x) for x in ("prompt_n", "predicted_n", "cache_n")] != [tb.get(x) for x in ("prompt_n", "predicted_n", "cache_n")]:
            fails["timings_counts"] += 1
            print("TIMINGS DIFF", k)
        if set(ra) != set(rb) or set(ta) != set(tb):
            fails["keys"] += 1
            print("KEYS DIFF", k, set(ra) ^ set(rb), set(ta) ^ set(tb))
        if ra.get("model") != rb.get("model"):
            fails["model"] += 1
            print("MODEL DIFF", k, ra.get("model"), rb.get("model"))
        if ra.get("system_fingerprint") != rb.get("system_fingerprint"):
            fails["fingerprint"] += 1
        fr = ra["choices"][0]["finish_reason"]
        finish[fr] = finish.get(fr, 0) + 1
    print(f"items: {n}")
    for k, v in fails.items():
        print(f"  {k:15s} identical {n - v}/{n}")
    print("  finish_reason (server):", finish)
    ok = all(v == 0 for k, v in fails.items() if k != "model")
    print("DEEP PARITY:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
