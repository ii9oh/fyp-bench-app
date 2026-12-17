# Native engine (`native/engine`)

> Implements DESIGN.md D1, D2, D3, D7 (engine side), D8 and D9, and §5. The decision record is ADR 0002, and the evidence is `docs/research/05-llama-parity.md` (Option A).

## 1. How it works

`fyp_engine` links llama.cpp's own **`server-context`** static library (`tools/server/server-{context,common,task,queue,schema,chat,stream,…}.cpp`, the code `llama-server` runs) and calls the route handlers in-process. There is no socket and no httplib. The request body is the exact runner.py body, so template rendering, BOS handling, the sampler chain, the user grammar, stop rules, content parsing, timings and the JSON shape are llama-server's own.

### Load (`fyp_engine_load`)
Mirrors `llama_server()` in `tools/server/server.cpp` at `5e03bdd`, step by step:

| server.cpp | fyp_engine.cpp |
|---|---|
| `setlocale(LC_NUMERIC,"C")`, `common_init()`, `llama_backend_init()` | once per process (`std::call_once`), with `LC_ALL` instead of `LC_NUMERIC` (DESIGN §5; this matches a CLI process, which starts in the "C" locale anyway). On Android and iOS the log sink is installed first (see "Logs") |
| `server_stream_session_manager_start()` | skipped: stream sessions exist only for requests with an `X-Conversation-Id` header, which the engine never sends |
| `common_params_parse(argc, argv, params, LLAMA_EXAMPLE_SERVER)` | same, after argument validation (below); its stderr is captured for the duration so the parser's reason goes into `err_out` |
| `llama_numa_init(params.numa)` | same |
| `common_params_print_info` | same (logging only) |
| embeddings: `n_batch = n_ubatch` clamp | same |
| `n_parallel < 0 → n_parallel = 4, kv_unified = true` | same |
| `kv_unified_per_slot` KV pool sizing when `-c` is not given | same |
| `model_alias.insert(model.get_name())` | same |
| `server_routes routes(params, ctx_server)` before `load_model` | same (heap-allocated, freed before the context) |
| `ctx_http.init`, MCP, tools, router, signal handlers | skipped: none of them affects inference |
| `common_models_handler_apply(models_handler, params)` | same; a no-op for a local `-m`, since remote flags are rejected |
| `ctx_server.load_model(params)`, `routes.update_meta(ctx_server)` | same |
| `ctx_server.start_loop()` on the main thread (8 MiB stack rlimit) | on a dedicated pthread (D8) created with an **8 MiB stack** (`pthread_attr_setstacksize`), the same size the reference gives it: the main thread on Mac/Android, and `thread.stackSize = 8 << 20` in the HARNESS iOS `ServerController`. A default secondary thread would get 512 KiB on Darwin and about 1 MiB on bionic |

### Requests
- `fyp_engine_chat` calls `routes->post_chat_completions` with a `server_http_req{path="/v1/chat/completions", body=request_json, should_stop}`. `should_stop` returns true when the request is cancelled, the engine is being freed, or the server loop thread has died; the server polls it every `HTTP_POLLING_SECONDS` (1 s). With all three false (every normal request) it behaves exactly as llama-server's `should_stop`.
- **Cancel is per request, not a flag the next request clears.** `fyp_engine_cancel` sets a sticky flag. A request that is running sees it at the next poll and returns 499. If no request is running (for example, the chat is still in the Dart worker isolate's queue), the next `fyp_engine_chat` / `fyp_engine_apply_template` returns 499 at once without running. The flag is cleared when the request that held the engine mutex returns, never on entry, so the request after that runs normally. Remaining race: a cancel that lands after a request has produced its result but before the caller sees it cancels the next request; the app only cancels on Stop, after which it sends no further chat.
- **Dead server loop.** The loop thread catches any exception from `start_loop()` (upstream llama-server would crash), logs it and sets `loop_done`. A request waiting on it then returns 500 `server loop stopped` within about 1 s instead of hanging, and every later request returns that error at once. It is never reported as a user cancel (499). The engine must then be freed.
- `fyp_engine_apply_template` calls `routes->post_apply_template`, which is `POST /apply-template`.
- `fyp_engine_props` calls `routes->get_props`, which is `GET /props`, and adds `n_ctx` (the slot context, the same value runner.py logs) and `engine_args` at top level.
- Every handler call is wrapped in a copy of server.cpp's `ex_wrapper`, so errors come back in the same `{"error":{code,message,type}}` shape with the same status codes (400 for `invalid_argument`/JSON errors, 500 otherwise). A cancelled request returns status **499** with `{"error":{"code":499,"message":"request cancelled","type":"cancelled"}}`.
- Calls are serialised by a mutex, so there is one request at a time, the same as runner.py's sequential use. The server still has 4 slots with `kv_unified`; idle slots are cleared on every new task, as in llama-server.

### Free (`fyp_engine_free`)
It sets a `closing` flag (a request that takes the mutex after this returns 499 at once), sets the cancel flag and waits for any in-flight request. It then calls `terminate()` until the loop thread returns: `start_loop()` sets `running=true` on entry, so a single early terminate could be lost. Then it joins the thread, destroys the routes, and destroys `server_context`, which frees the model, the context and the Metal buffers. The backend stays initialised for the life of the process.

### Safety at the C boundary
- No exception crosses it. Every entry point has `catch (...)`.
- **`exit()` cannot be caught**, so `fyp_engine_load` validates the arguments *before* `common_params_parse`:
  - Every `--` argument is first normalised the way `arg.cpp` `parse_cli_args` does it (`_` → `-`), so `--list_devices`, `--cache_list`, `--chat_template` etc. are checked like their dashed forms.
  - `-m` must be present, and each `-m` must name a regular, readable file that starts with the `GGUF` magic.
  - The flags whose handlers call `exit()` are refused: `-h --help --usage --version -cl --cache-list --completion-bash --list-devices`.
  - A `--chat-template` or `--chat-template-file` is pre-checked with `common_chat_verify_template`, because a failure there makes the parser `exit(1)`. If `LLAMA_ARG_JINJA` / `LLAMA_ARG_NO_JINJA` is set in the environment, the template must verify both with and without Jinja.
  - The environment variables `LLAMA_ARG_CHAT_TEMPLATE` and `LLAMA_ARG_CHAT_TEMPLATE_FILE` are refused (same `exit(1)` path; no reference run sets them).
  - After parsing, any remote model (`-hf`, `-mu`, `-dr`, remote draft or mmproj) is refused, so nothing is ever downloaded.
- When the parser rejects the arguments (it reports why only with `fprintf(stderr, ...)`), fd 2 is pointed at a pipe for the duration of the parse and the text is put into `err_out` (`invalid engine arguments: error: invalid argument: --foo`), then written to the real stderr too.
- Remaining risk:
  - `GGML_ABORT`/`GGML_ASSERT` inside llama.cpp (for example, a corrupt GGUF that passes the magic check, or a Metal device failure) still aborts the process. llama-server would abort in the same places.
  - A `chat-template` in a `config.ini` (`/etc/llama.cpp/config.ini` or `~/.config/llama.cpp/config.ini`, which the parser reads like llama-server does) is not pre-checked. Neither file exists in an app sandbox.

### Logs
llama.cpp's `common_log` writes only to stdout/stderr (or a `--log-file`), with no Android or Apple sink. In an Android app process stdout/stderr are `/dev/null`, and on iOS they reach only an attached Xcode console, while the reference runs keep the log (`android_deploy.sh`: `> server.log 2>&1`; iOS `ServerController`: `--log-file`). So, once per process and before `common_init()`, the engine points fd 1 and 2 at a pipe and a detached thread forwards each line:
- Android: `__android_log_write(ANDROID_LOG_INFO, "fyp_engine", line)` (read with `adb logcat -s fyp_engine`). The `.so` now also NEEDs `liblog.so` (NDK system library).
- iOS: `os_log` subsystem `com.sohaibalamodi.fypbench`, category `fyp_engine` (Console.app or `log collect`). Skipped when stderr is a TTY (launched from Xcode), where the console already shows it.
- Mac (`engine_cli`): unchanged, stderr.
A plan may still add `--log-file <path>` to the engine args; that is a normal llama.cpp flag and does not affect inference.

## 2. Exported C API (`native/engine/fyp_engine.h`)

```c
fyp_engine * fyp_engine_load(int32_t argc, const char ** argv, char ** err_out);    // argv[0] ignored
char *       fyp_engine_chat(fyp_engine * e, const char * request_json, int32_t * status_out);
char *       fyp_engine_apply_template(fyp_engine * e, const char * request_json); // {"prompt": ...}
char *       fyp_engine_props(fyp_engine * e);
char *       fyp_engine_info(void);
char *       fyp_sha256_file(const char * path);                                    // lowercase hex or NULL
void         fyp_engine_cancel(fyp_engine * e);
void         fyp_engine_free(fyp_engine * e);
void         fyp_string_free(char * s);
```
- Every returned `char *` is `malloc`'d and must be released with `fyp_string_free`. This includes `*err_out`, which is `NULL` on success.
- `fyp_engine_load`, `_chat` and `_apply_template` block, so call them from the worker isolate. `fyp_engine_cancel` may be called from any thread. It cancels exactly one request: the running one, or the next one if none is running (see "Requests").
- `fyp_engine_free` must not run concurrently with any other call on the same engine except `fyp_engine_cancel`, and no call may start once free has been entered. The Dart side guarantees this: every call goes through the one worker isolate, and the UI isolate's cancel address is cleared before the free is sent.
- `fyp_engine_info()` returns:
  - `engine_version`, `llama_commit`, `llama_build_number`, `build_info`;
  - `build_flags`: the *effective* CMake cache values, computed at configure time, not a string the scripts pass in;
  - `compiler`, `build_target`, `system_info`.
- Export lists:
  - Android: `exports.map` (`global: fyp_*; local: *;`).
  - iOS: `exports.txt` (explicit `_fyp_*` names) for `-Wl,-exported_symbols_list`.

## 3. Build

`native/engine/CMakeLists.txt`:
- Uses `add_subdirectory(../llama.cpp llama EXCLUDE_FROM_ALL)` with `BUILD_SHARED_LIBS=OFF` and `CMAKE_POSITION_INDEPENDENT_CODE=ON`.
- Forces `LLAMA_BUILD_COMMON/TOOLS/SERVER=ON`, because `server-context` is defined in `tools/server`.
- Forces tests, examples, app and the web UI off (no UI download).
- The D3 flags come from the build scripts.

Targets:
- **`fyp_engine`**
  - Android: `SHARED` with `-Wl,--version-script=exports.map -Wl,--exclude-libs,ALL -Wl,-z,max-page-size=16384`. llama, ggml, common, mtmd and server-context are all linked statically (pass `ANDROID_STL=c++_static`).
  - iOS and host: `STATIC`.
- **`engine_cli`**: host only.

Mac (`native/build_host.sh`, output in `native/build-host/`, which is outside iCloud Desktop):
```bash
native/build_host.sh            # configure + build engine_cli, then prints engine_cli info
```
- Flags are the HARNESS `scripts/build_llamacpp.sh` Mac build's: Release, `CMAKE_OSX_ARCHITECTURES=arm64`, `LLAMA_OPENSSL=OFF`, `LLAMA_BUILD_TESTS=OFF`, and llama.cpp defaults otherwise (`GGML_NATIVE=ON`, Metal with the embedded library, Accelerate BLAS). The compiler is AppleClang (`/usr/bin/c++`) and the generator is `~/myenv` cmake + Ninja.
- The only difference is static instead of shared linking.
- Checked: the per-file `FLAGS`/`DEFINES` in `build.ninja` for `ggml-cpu.c`, `llama-context.cpp` and `server-context.cpp` are identical to HARNESS `vendor/llama.cpp/build-mac`. The only extra defines in the HARNESS build are the shared-library ones (`GGML_SHARED`, `GGML_BACKEND_SHARED`, `*_EXPORTS`). Both builds report `build_target "Darwin x86_64"`, because the pip cmake runs under Rosetta. Both still compile arm64 with `-mcpu=native+dotprod+noi8mm+nosve+nosme`.

Android and iOS builds use the same CMakeLists from `native/build_android.sh` / `native/build_ios.sh`, with the D3 flags.

## 4. engine_cli

```
engine_cli info
engine_cli template <model> <requests.jsonl> [engine args...]          # stdout: {"item_id","response":{"prompt"}}
engine_cli chat     <model> <requests.jsonl> <out.jsonl> [engine args...]
engine_cli reload   <model> <n> [engine args...]                       # load/chat/free n times
engine_cli cancel   <model> [engine args...]                           # cancel after 2 s, then one normal chat;
                                                                       # then cancel while idle: next chat 499, the one after 200
engine_cli badargs  <model>                                            # argv that would exit() must fail the load instead
```
- **Engine args** default to the Mac reference (`scripts/mac_server.sh`): `-c 4096 --jinja -ngl 99`. Any args given replace the default completely.
- **Request rows** are `{"item_id", …, "body": {...}}`. A row without `body` is sent as the body itself.
- **`chat` output** is one line per request: `{"item_id", "status", "wall_ms", "response": <the response JSON verbatim>}`, followed by `<out.jsonl>.meta.json` (engine info, props, argv, load_ms, model sha256). Keeping the full response makes the parity comparison against llama-server's `/v1/chat/completions` output field-for-field: `choices[0].message.content`, `finish_reason`, `usage`, `timings.prompt_n` and `timings.predicted_n`.

## 5. Verification evidence (2026-10-20, Mac M1, `native/build-host/engine_cli`)

**Build:** `native/build_host.sh` completed with exit 0 in 3 m 31 s.

**`engine_cli info`:**
```json
{"engine_version":"1","llama_commit":"5e03bdd87","llama_build_number":11434,"build_info":"b11434-5e03bdd87","build_flags":"CMAKE_BUILD_TYPE=Release CMAKE_SYSTEM_NAME=Darwin CMAKE_OSX_ARCHITECTURES=arm64 BUILD_SHARED_LIBS=OFF GGML_NATIVE=ON GGML_OPENMP=ON GGML_OPENMP_ENABLED=OFF GGML_LLAMAFILE=ON GGML_CPU_KLEIDIAI=OFF GGML_CPU_REPACK=ON GGML_METAL=ON GGML_METAL_EMBED_LIBRARY=ON GGML_BLAS=ON GGML_BLAS_VENDOR=Apple GGML_ACCELERATE=ON LLAMA_OPENSSL=OFF LLAMA_SUBPROCESS=ON CXX=AppleClang-21.0.0.21000101","compiler":"AppleClang 21.0.0.21000101","build_target":"Darwin x86_64","system_info":"MTL : EMBED_LIBRARY = 1 | CPU : NEON = 1 | ARM_FMA = 1 | FP16_VA = 1 | DOTPROD = 1 | LLAMAFILE = 1 | ACCELERATE = 1 | REPACK = 1 | "}
```

**`engine_cli reload HARNESS/models/spike/Llama-3.2-1B-Instruct-Q4_K_M.gguf 3`** (exit 0). The log shows `n_slots = 4, n_ctx_slot = 4096, kv_unified = 'true'` on each load, matching llama-server.
```
reload 1/3: PASS load_ms=1895 chat_ms=130 free_ms=65 status=200 content="Yes."
reload 2/3: PASS load_ms=661 chat_ms=128 free_ms=92 status=200 content="Yes."
reload 3/3: PASS load_ms=728 chat_ms=121 free_ms=37 status=200 content="Yes."
reload: PASS (3/3 passed, outputs identical)
```
**Memory across reloads:** `/usr/bin/time -l` reports a peak memory footprint of 246.7 MB for 1 reload and 248.8 MB for 6 reloads with the default load mode. That number **cannot see the weights**: with mmap the ~0.8 GB GGUF is clean, file-backed pages, which `phys_footprint` leaves out (`docs/research/07-device-apis.md`), so on its own it shows only that the context and KV buffers do not leak.

To make a model leak visible the test was repeated with mmap off, so the weights are copied into counted memory (2026-10-20, same model, `-c 4096 --jinja -ngl 99 --load-mode none`; this llama.cpp has no `--no-mmap`, `--load-mode none` replaces it): peak footprint **1493.2 MB for 1 reload and 1494.8 MB for 6 reloads** (+1.6 MB; maximum RSS 1151 MB → 1386 MB is file cache reuse, not footprint), all PASS. Six free → load cycles that each copy the 0.8 GB model would add ≥ 4 GB if a model leaked; they add 1.6 MB. **D9 holds on the Mac: in-process model switching does not leak the model or the context.** This is Mac-only evidence; the reload test still has to be repeated on each phone (`/proc/self/maps` on Android, `footprint` on iOS) before relying on D9 there (docs/STATUS.md).

**`engine_cli chat`**, with 2 runner.py-style bodies built from the HARNESS `prompts.build_messages` and `date_string` pinned. The first is ARC `arc-MCAS_2006_9_44`: `max_tokens 8`, GBNF `root ::= "A" | "B" | "C" | "D"`. The second is GSM8K `gsm8k-263`: `max_tokens 512`.
```
[1/2] "arc-MCAS_2006_9_44" status=200 wall_ms=299  finish=stop prompt_n=155 predicted_n=2   prompt_ms=253.8 predicted_ms=19.2   text="A"
[2/2] "gsm8k-263"          status=200 wall_ms=3122 finish=stop prompt_n=133 predicted_n=153 prompt_ms=195.6 predicted_ms=2918.7 text="To solve this problem, … 11 (Harry's trees) - 3 (Ferdinand's trees) = 8\n\nThe final answer is: 8"
```
- Both responses are full `chat.completion` objects with `usage`, `timings` (`prompt_n`, `prompt_ms`, `predicted_n`, `predicted_ms`, `*_per_second`) and `system_fingerprint "b11434-5e03bdd87"`.
- The grammar constrained the MC answer to one letter. `predicted_n=2` counts the EOG token, as described in research §6.
- `engine_cli template` rendered `Today Date: 26 Jul 2024` (date pin effective) with no duplicated BOS text in the prompt.

**Other checks:**
- **`engine_cli cancel`:** returned status 499 after 3028 ms (cancel at 2 s plus the server's 1 s poll). The next request on the same engine returned status 200. Result: `cancel: PASS`.
- **Error paths (no exit, no crash):**

  | Input | Result |
  |---|---|
  | missing model | `model file not found` |
  | `--help` | `argument not allowed in the engine (it exits the process)` |
  | `-hf foo/bar` | `remote models are not supported` |
  | unknown flag | `invalid engine arguments` |
  | body `{"messages":5}` | 400 `Expected 'messages' to be an array` |
  | body without messages | 400 `'messages' is required` |

- **`fyp_sha256_file`:** returned `6f85a640…611df83`, which matches `shasum -a 256`.

**Android CMake check** (scratch build in `/tmp/fyp_engine_android_check`, not the app's artefact). The configuration was NDK 27.0.12077973, `android-28`, `arm64-v8a`, `c++_static`, with the D3 flags. `--target fyp_engine` built with exit 0. Checks on the result:
- `llvm-nm -D --defined-only` lists exactly the 9 `fyp_*` symbols.
- `NEEDED` lists only `libm.so`, `libdl.so` and `libc.so`, with no `libc++_shared`. (Since the log sink, also `liblog.so`; see §6.)
- Every `LOAD` segment is aligned to `0x4000`.
- The file is 9.6 MB after `llvm-strip --strip-unneeded` (163.6 MB unstripped).
- The recorded `build_flags` contain `GGML_NATIVE=OFF GGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16 GGML_OPENMP=OFF GGML_LLAMAFILE=OFF GGML_CPU_KLEIDIAI=OFF GGML_CPU_REPACK=ON LLAMA_OPENSSL=OFF LLAMA_SUBPROCESS=OFF CXX=Clang-18.0.1`.

**Still to do (later agents):**
- Parity: 100% identical against `llama-server` on the 30 smoke requests, recorded in `docs/PARITY.md`.
- Device builds: `build_android.sh` / `build_ios.sh`, plus the `nm` export checks on the final artefacts.

## 6. Safety fixes (2026-10-20, review native-safety-01..05, 08)

| Finding | Change |
|---|---|
| 01 cancel lost before the mutex | Sticky per-request cancel, consumed when the request returns; `closing` flag set first by `fyp_engine_free` |
| 02 dead loop thread hangs chat | `should_stop` includes `loop_done`; 500 `server loop stopped` (never 499) |
| 03 logs lost on device | stdout/stderr → logcat / os_log; parser reason in `err_out` |
| 04 `_` spellings and env bypass `validate_args` | `_` → `-` normalisation; `LLAMA_ARG_CHAT_TEMPLATE(_FILE)` refused; env Jinja handled |
| 05 loop thread stack | pthread with an 8 MiB stack, as in the references |
| 08 `fyp_sha256_file` exceptions | buffer allocated before `fopen`; `try`/`catch` closes the file and returns NULL |

None of these touches inference. Re-verified on the Mac M1 after `native/build_host.sh`:
- **Parity, 30 smoke set** (`smoke30.jsonl`, sha256 `00014244…4bc9ea`, same as `docs/PARITY.md`): `bench.parity` → `PARITY: 100% IDENTICAL` (exit 0). Prompts byte-identical 30/30; `content`, `reasoning_content`, `finish_reason`, `prompt_n`, `predicted_n`, `usage` 30/30; full `choices` arrays 30/30. Σ `prompt_n` 5400 and Σ `predicted_n` 6909 on both sides. `system_fingerprint` differs only as before (`b1-5e03bdd` vs `b11434-5e03bdd87`). The engine's `choices` are also identical to the run2 engine outputs in `docs/parity-evidence/run2`. Raw files: `docs/parity-evidence/run3/`.
- **`engine_cli reload <model> 3 -c 4096 -ngl 99 --jinja`:** PASS, 3/3, outputs identical.
- **`engine_cli cancel`:** 499 after ~2 s, then 200; idle cancel → next chat 499 in 0.0 ms, the one after 200. `cancel: PASS`.
- **`engine_cli badargs`:** 9/9 PASS, no exit: `--help`, `--list-devices`, `--list_devices`, `--cache_list`, `--completion_bash`, `--chat-template '{% if %}'`, `--chat_template '{% if %}'`, `LLAMA_ARG_CHAT_TEMPLATE=bad`, and `--no-such-flag` → `invalid engine arguments: error: invalid argument: --no-such-flag`.
- **Device builds:** `native/build_android.sh` exit 0 (`exports OK: 9 fyp_* symbols`, `NEEDED: libc.so libdl.so liblog.so libm.so`, `LOAD alignment: 0x4000`); `native/build_ios.sh` exit 0 (`fyp_* OK: 9 symbols`, arm64, 35 metallib groups). `__android_log_write` / `os_log_create` and `pthread_attr_setstacksize` are referenced in the device artefacts; the host `engine_cli` has no platform sink.
- Not covered on the Mac: the dead-loop path (no way to make `start_loop()` throw without patching llama.cpp) and the logcat / os_log output itself (needs a device).
