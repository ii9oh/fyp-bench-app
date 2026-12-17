# Parity: `engine_cli` vs `llama-server` (Mac)

> DESIGN.md §9 native bar, ADR 0002, `docs/research/05-llama-parity.md` "Parity test plan".
> Run on 2026-10-20 on a MacBook M1 (8 GB), Metal, one model process at a time.

## Result

**PASS. `engine_cli` matches `llama-server` 100% on the 30 smoke requests, and also on a 60-request set.**

| Check | 30 smoke set | 60 set |
|---|---|---|
| Prompts (`/apply-template` vs `fyp_engine_apply_template`), byte-identical | 30/30 | 60/60 |
| `choices[0].message.content` identical | 30/30 | 60/60 |
| `reasoning_content` identical | 30/30 | 60/60 |
| `finish_reason` identical | 30/30 | 60/60 |
| `timings.prompt_n` identical | 30/30 | 60/60 |
| `timings.predicted_n` identical | 30/30 | 60/60 |
| `usage` object identical | 30/30 | 60/60 |
| `bench.parity` verdict (exit code) | `PARITY: 100% IDENTICAL` (0) | `PARITY: 100% IDENTICAL` (0) |
| Non-200 responses (server / engine) | 0 / 0 | 0 / 0 |

Secondary checks, all passing:

- **Order independence:** the engine ran the 30 requests in a seeded shuffled order (`random.Random(42)`). The results were 100% identical to the in-order engine run and to the server.
- **Server stability across runs:** the 30 smoke items are a subset of the 60 set (`--limit 6` takes the same first 3 items per benchmark/language). In the two separate server runs, those 30 items were 100% identical.
- **`/props`:** server `/props` and engine `get_props` have the same 70 keys. All values match, including `default_generation_settings`, `total_slots`, `chat_template` and `modalities`, apart from four expected differences. `build_info` is `b1-5e03bdd` vs `b11434-5e03bdd87` (same commit; the HARNESS build has no git build number). `media_marker` is random for each process. `engine_args` and `n_ctx` are extra keys that only the engine adds.
- **Reload ×3:** PASS (see below).

Nothing in `native/engine/fyp_engine.cpp` had to change for parity.

**Re-run after the native safety fixes (2026-10-20, `docs/ENGINE.md` §6):** same 30 smoke set (same sha256), fresh `llama-server` run then `engine_cli` run, never together. `PARITY: 100% IDENTICAL` (exit 0); prompts byte-identical 30/30; `content`, `reasoning_content`, `finish_reason`, `prompt_n`, `predicted_n`, `usage` and full `choices` 30/30; Σ `prompt_n` 5400, Σ `predicted_n` 6909 on both sides. Reload ×3 PASS. Raw files in `docs/parity-evidence/run3/`. The engine was used as built by `native/build_host.sh`, which reported no changes since the engine agent's build.

## Setup

| | Reference | Engine |
|---|---|---|
| Binary | HARNESS `vendor/llama.cpp/build-mac/bin/llama-server` (arm64) | `native/build-host/engine_cli` (arm64, built by `native/build_host.sh`) |
| llama.cpp commit | `5e03bdd8700948b9c41c54dd1b00f28a2aebc03f` | `5e03bdd8700948b9c41c54dd1b00f28a2aebc03f` (`native/llama.cpp` checkout) |
| Args | `-m <model> -c 4096 --jinja -ngl 99 --port 8080` | `-c 4096 -ngl 99 --jinja` |
| Slots / KV | `n_slots = 4, n_ctx_slot = 4096, kv_unified = 'true'` | same (from the engine log) |
| Transport | HTTP, sequential, Python `requests` | in-process `server_routes` calls |

- **Model:** HARNESS `models/spike/Llama-3.2-1B-Instruct-Q4_K_M.gguf`, sha256 `6f85a640a97cf2bf5b8e764087b1e83da0fdb51d7c9fab7d0fece9385611df83`.
- **Engine build info:** `b11434-5e03bdd87`, AppleClang 21.0.0, `GGML_METAL=ON GGML_METAL_EMBED_LIBRARY=ON GGML_BLAS=ON (Apple) GGML_NATIVE=ON GGML_CPU_REPACK=ON GGML_LLAMAFILE=ON`, static.

### Request sets

These come from `bench.export_requests` in HARNESS. Every body has `temperature 0`, `seed 0`, `cache_prompt false` and `chat_template_kwargs.date_string = "26 Jul 2024"` (D6). MC items use `max_tokens 8` and a GBNF letter grammar. GSM8K and MGSM use `max_tokens 512`.

| File | Items | sha256 |
|---|---|---|
| `smoke30.jsonl` (`--limit 3`) | 30: MMLU, ARC, HellaSwag, GSM8K ×3 each; MGSM en/zh/ja/th/bn/sw ×3 each | `00014244bc138eaa975b1c11da87e0228c7cb4f4d3b3c0ed1c3b52858e4bc9ea` |
| `set60.jsonl` (`--limit 6`) | 60: the same mix with 6 per benchmark/language | `aad4879d790c7776b2e8651f447d555157b7416de12b520d8ade695b970a00b8` |

The mix of `finish_reason` values covers both early stop and truncation. On the 30 set, 24 requests ended with `stop` and 6 with `length`; on the 60 set it was 44 `stop` and 16 `length`. All the `length` cases are MGSM zh/ja/th/bn/sw answers cut off at 512 tokens, so the comparison includes outputs truncated in the middle of multi-byte UTF-8 text. Grammar-constrained MC answers are `predicted_n = 2` (letter + EOG).

## Method / commands

HARNESS = `"/Users/sohaib/Desktop/APU/Semester 2/RMCE/final assignment/fyp-bench"`, using Python from `~/myenv`. The server and `engine_cli` never ran at the same time.

```bash
# 1. Export the request bodies (HARNESS)
python3 -m bench.export_requests --limit 3 --out /tmp/fyp_parity/smoke30.jsonl
python3 -m bench.export_requests --limit 6 --out /tmp/fyp_parity/set60.jsonl

# 2. Reference: start the server, then POST each body sequentially, then stop the server
"$HARNESS/vendor/llama.cpp/build-mac/bin/llama-server" -m "$MODEL" -c 4096 --jinja -ngl 99 --port 8080 &
caffeinate -i -w $! &
python3 server_client.py /tmp/fyp_parity/smoke30.jsonl /tmp/fyp_parity/run2/server_s30a   # then kill the server
#   server_client.py: GET /props; POST /apply-template for every body -> <prefix>.prompts.jsonl;
#   then POST /v1/chat/completions for every body -> <prefix>.chat.jsonl
#   lines are {"item_id", "status", "wall_ms", "response": <server JSON verbatim>}

# 3. Engine (same request file, same args)
native/build_host.sh
E=native/build-host/engine_cli
caffeinate -i $E template "$MODEL" /tmp/fyp_parity/smoke30.jsonl -c 4096 -ngl 99 --jinja > engine_s30a.prompts.jsonl
caffeinate -i $E chat     "$MODEL" /tmp/fyp_parity/smoke30.jsonl engine_s30a.chat.jsonl -c 4096 -ngl 99 --jinja

# 4. Compare (HARNESS)
python3 -m bench.parity /tmp/fyp_parity/run2/server_s30a.chat.jsonl /tmp/fyp_parity/run2/engine_s30a.chat.jsonl
#   plus a small script that byte-compares prompts[item].response.prompt (UTF-8 bytes) and checks
#   content, reasoning_content, finish_reason, timings.prompt_n, timings.predicted_n and usage separately.

# 5. Reload
caffeinate -i $E reload "$MODEL" 3 -c 4096 -ngl 99 --jinja
```

The 60 set and the shuffled 30 set ran the same way. The raw outputs are in `/tmp/fyp_parity/run2/` (`server_s30a.*`, `server_s60.*`, `engine_s30a.*`, `engine_s60.*`, `engine_s30shuf.*`, `reload.*`). `/tmp` is cleared on reboot, so to reproduce them, re-run the commands above.

### Raw tool output

```
$ python3 -m bench.parity server_s30a.chat.jsonl engine_s30a.chat.jsonl
items compared: 30 (only in A: 0, only in B: 0)
identical text:   30/30 (100.0%)
identical tokens: 30/30 (100.0%)  (prompt_tokens and output_tokens)

PARITY: 100% IDENTICAL

$ python3 -m bench.parity server_s60.chat.jsonl engine_s60.chat.jsonl
items compared: 60 (only in A: 0, only in B: 0)
identical text:   60/60 (100.0%)
identical tokens: 60/60 (100.0%)  (prompt_tokens and output_tokens)

PARITY: 100% IDENTICAL
```

## Per-item results (30 smoke set)

| item_id | prompt_n | predicted_n | finish | content (first 24 chars) | identical |
|---|---:|---:|---|---|---|
| mmlu-107 | 92 | 2 | stop | `B` | yes |
| mmlu-124 | 109 | 2 | stop | `A` | yes |
| mmlu-394 | 115 | 2 | stop | `A` | yes |
| arc-MCAS_2006_9_44 | 155 | 2 | stop | `A` | yes |
| arc-Mercury_7166425 | 128 | 2 | stop | `A` | yes |
| arc-Mercury_7186568 | 118 | 2 | stop | `B` | yes |
| hellaswag-712 | 132 | 2 | stop | `A` | yes |
| hellaswag-951 | 168 | 2 | stop | `A` | yes |
| hellaswag-1085 | 135 | 2 | stop | `A` | yes |
| gsm8k-263 | 133 | 153 | stop | `To solve this problem, w` | yes |
| gsm8k-265 | 170 | 196 | stop | `To find the total price ` | yes |
| gsm8k-284 | 178 | 267 | stop | `To solve this problem, w` | yes |
| mgsm-en-0 | 153 | 348 | stop | `To solve this problem, w` | yes |
| mgsm-en-11 | 151 | 241 | stop | `To solve this problem, w` | yes |
| mgsm-en-20 | 149 | 311 | stop | `To solve this problem, w` | yes |
| mgsm-zh-0 | 171 | 512 | length | `首先，我们需要计算珍妮特每天下蛋的总量。由于她每` | yes |
| mgsm-zh-11 | 165 | 215 | stop | `图拉去烘焙店买了各种不同的糕点。首先，我们需要计` | yes |
| mgsm-zh-20 | 171 | 231 | stop | `我们一步一步地解决这个问题。  首先，我们知道我` | yes |
| mgsm-ja-0 | 176 | 512 | length | `まず、ジャネットが毎日生む卵の総数を調べる必要が` | yes |
| mgsm-ja-11 | 176 | 286 | stop | `まず、トゥーラが購入したドーナッツの数を計算する` | yes |
| mgsm-ja-20 | 177 | 233 | stop | `まず、オレンジジュースの容積を調べます。水からな` | yes |
| mgsm-th-0 | 198 | 295 | stop | `ขั้นตอน 1: ขั้นแรก เราต้` | yes |
| mgsm-th-11 | 181 | 512 | length | `ขั้นตอนแรก: เพิ่มจำนวนโด` | yes |
| mgsm-th-20 | 211 | 265 | stop | `ขั้นตอนแรก: คำนวณปริมาณน` | yes |
| mgsm-bn-0 | 405 | 512 | length | `প্রথমে জেনেটের হাঁসের মো` | yes |
| mgsm-bn-11 | 290 | 512 | length | `প্রথমে টুলা বেকারিতে কিন` | yes |
| mgsm-bn-20 | 372 | 512 | length | `আসুন এই সমস্যাটি সমাধান ` | yes |
| mgsm-sw-0 | 211 | 215 | stop | `Kwanza, hebu tuhesabu id` | yes |
| mgsm-sw-11 | 211 | 253 | stop | `Kwanza, hebu tuhesabu gh` | yes |
| mgsm-sw-20 | 199 | 310 | stop | `Kwanza, hebu tuchambue s` | yes |

Totals: `prompt_n` 5400, `predicted_n` 6909 on both sides. For the 60 set: 10493 and 14972 on both sides.

## Timings (informational, not a parity criterion)

| Set | Side | Σ prompt_ms | Σ predicted_ms | Σ wall_ms |
|---|---|---:|---:|---:|
| 30 | server | 10 336.5 | 291 143.0 | 309 555.0 |
| 30 | engine | 8 914.3 | 249 028.4 | 260 113.7 |
| 60 | server | 23 871.8 | 506 971.0 | 543 509.5 |
| 60 | engine | 30 163.6 | 627 400.2 | 687 353.9 |

Speed differences go in both directions between runs (the engine was 14% faster on the 30 set and 24% slower on the 60 set). This points to the thermal state of the passively cooled M1 and the order of the runs, not to a systematic overhead. Server `wall_ms` also includes HTTP and JSON over loopback. Comparing speed was not the goal here; device speed is measured on phones with the app.

## Reload ×3

```
$ engine_cli reload "$MODEL" 3 -c 4096 -ngl 99 --jinja      (exit 0)
reload 1/3: PASS load_ms=4392 chat_ms=152 free_ms=101 status=200 content="Yes."
reload 2/3: PASS load_ms=3316 chat_ms=154 free_ms=153 status=200 content="Yes."
reload 3/3: PASS load_ms=3861 chat_ms=145 free_ms=155 status=200 content="Yes."
reload: PASS (3/3 passed, outputs identical)
```

Every load logged `n_slots = 4, n_ctx_slot = 4096, kv_unified = 'true'`.

## Conclusion and limits

- The §9 native bar is met. On the Mac, the in-process engine (Option A, ADR 0002) produces byte-identical prompts and identical `content`, `finish_reason`, `prompt_n` and `predicted_n` to `llama-server` at the same commit, on all 30 smoke requests and on 60 requests. It is order-independent, and free → load works ×3.
- Token ids were not compared directly, because the engine has no `/tokenize` call. The prompt strings are byte-identical and `prompt_n` matches on every item, so tokenisation is the same in practice.
- Logprob diagnostics were not needed because there was no divergence.
- Only Metal on the Mac was covered. Device parity (iOS Metal vs the old FYPBench app; Android CPU with the same `-t N` as the reference) is a separate step and is not covered here (05-llama-parity "Device runs"). Only one model (Llama 3.2 1B Q4_K_M) was tested; thinking, SWA and hybrid models are untested.
