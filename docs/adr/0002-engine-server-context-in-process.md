# ADR 0002 — Engine wraps llama.cpp server_context in-process

**Status:** accepted (2026-10-20)

**Context.** Study data so far comes from `llama-server` (`/v1/chat/completions`, greedy, `--jinja`). The app must produce comparable output. A hand-written decode loop has to copy about 15 server behaviours (template rendering, BOS de-duplication, sampler chain, grammar handling, SWA/hybrid prompt checkpointing, stop rules, content parsing). Getting any of them wrong breaks comparability (`docs/research/05-llama-parity.md`).

**Decision.** Link llama.cpp's own `server-context` library and call `server_routes::post_chat_completions` in-process with the exact runner.py body. There is no socket. Alternatives: A0, running `llama_server()` with a loopback listener (proven on iOS in the native FYPBench), is the fallback; B, a hand-written loop, is rejected.

**Consequences.** The binary is larger. Parity has to be proven, not assumed: the `engine_cli` vs `llama-server` test on the Mac must be 100% token-identical before any device run. Model switching relies on `free → load` in one process, which is tested by `engine_cli reload`.
