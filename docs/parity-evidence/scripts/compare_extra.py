"""Byte-compare prompts and per-item fields (content, finish_reason, prompt_n, predicted_n, usage).
Usage: compare_extra.py <server_prefix> <engine_prefix>"""
import json, sys
def load(p):
    return {(r := json.loads(l))["item_id"]: r for l in open(p, encoding="utf-8") if l.strip()}
s, e = sys.argv[1], sys.argv[2]
sp, ep = load(s + ".prompts.jsonl"), load(e + ".prompts.jsonl")
same_p = [k for k in sp if k in ep and sp[k]["response"]["prompt"].encode() == ep[k]["response"]["prompt"].encode()]
print(f"prompts byte-identical: {len(same_p)}/{len(sp)} (engine has {len(ep)})")
sc, ec = load(s + ".chat.jsonl"), load(e + ".chat.jsonl")
fields = {"content": lambda r: r["choices"][0]["message"].get("content"),
          "reasoning_content": lambda r: r["choices"][0]["message"].get("reasoning_content"),
          "finish_reason": lambda r: r["choices"][0]["finish_reason"],
          "prompt_n": lambda r: r["timings"]["prompt_n"],
          "predicted_n": lambda r: r["timings"]["predicted_n"],
          "usage": lambda r: r["usage"]}
for name, f in fields.items():
    same = [k for k in sc if k in ec and f(sc[k]["response"]) == f(ec[k]["response"])]
    bad = [k for k in sc if k not in same]
    print(f"{name:18s} identical: {len(same)}/{len(sc)}" + (f"  diff: {bad}" if bad else ""))
fr = {}
for k in sc:
    x = fields["finish_reason"](sc[k]["response"]); fr[x] = fr.get(x, 0) + 1
print("finish_reason mix (server):", fr)
tot = lambda d, key: sum(d[k]["response"]["timings"][key] for k in d)
for key in ("prompt_n", "predicted_n", "prompt_ms", "predicted_ms"):
    print(f"sum {key:12s} server={tot(sc,key):10.1f} engine={tot(ec,key):10.1f}")
print(f"sum wall_ms      server={sum(sc[k]['wall_ms'] for k in sc):10.1f} engine={sum(ec[k]['wall_ms'] for k in ec):10.1f}")
