# FYP Bench: Design (binding)

> **Status:** binding for every implementation session. If code disagrees with this file, the code is wrong; to change a decision, edit this file and the ADR first.
> **Owner:** Alamodi Sohaib Mohammed Hasan (TP140148), MSc AI, APU.
> **Research evidence:** `docs/research/01..08` — read the section you need, not the whole file.
> **Sibling repo:** the Python harness and data live in `~/Desktop/APU/Semester 2/RMCE/final assignment/fyp-bench`, referred to below as **HARNESS**.

---

## 1. What the app is

FYP Bench is a single-screen Flutter app for iOS (iPhone 16 Pro, iOS 26) and Android (OUKITEL C51, Unisoc T606, Android 14, arm64). It runs quantized GGUF language models **fully on the phone**, unplugged. For each model it replays a fixed set of benchmark requests that the Mac exported, logs one JSONL row per request (output text, timings, device metrics), and makes the results available to the Mac by **HTTP upload** or by **pull** (`adb pull` / `xcrun devicectl device copy from`). The app does not score answers; the Mac does, with the same Python scorer used for every platform.

It replaces the earlier cable-tethered setup (`llama-server` on the phone, driven over USB or Wi-Fi). Cable charging heated the phone and broke energy measurement, and the Mac sleeping or the cable moving killed runs.

### Non-goals
No accounts, no backend, no model download from the internet, no in-app scoring, no chat UI, no navigation (one screen), no flavors.

## 2. Precedence for house style

1. The live code in `/Users/sohaib/Desktop/Nuvai/Code/Nuvai-CRM-App` (`apps/mobile`, `packages/*`) — see `docs/research/03-real-code.md`.
2. `/Users/sohaib/Desktop/Nuvai/Code/Nuvai-CRM/docs/build` (procedure) — see `docs/research/04-procedure.md`.
3. `/Users/sohaib/Desktop/Nuvai/Code/Nuvai-CRM/docs/app-dna` (mechanism only) — see `docs/research/01-dna-core.md`, `02-dna-ui.md`.

The owner explicitly asked for this house style, so it overrides the Provider/ChangeNotifier default in the global `~/.claude/CLAUDE.md` (ADR 0001).

## 3. Locked decisions

| # | Decision | Detail |
|---|---|---|
| D1 | **Engine = llama.cpp `server_context` in-process, no HTTP** | `native/engine/fyp_engine.cpp` wraps llama.cpp's own server library (`server-context` + `server_routes::post_chat_completions`) and feeds it the exact JSON body `runner.py` sends. Output then matches `llama-server` by construction (ADR 0002, `docs/research/05-llama-parity.md` Option A). |
| D2 | **llama.cpp pinned** | Git submodule `native/llama.cpp` at commit `5e03bdd` (the same commit as HARNESS `vendor/llama.cpp`). |
| D3 | **Build flags identical to the reference** | Android: NDK 27.0.12077973, android-28, arm64-v8a, `GGML_NATIVE=OFF`, `GGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16`, `GGML_OPENMP=OFF`, `GGML_LLAMAFILE=OFF`, `GGML_CPU_KLEIDIAI=OFF`, `LLAMA_OPENSSL=OFF`, Release. iOS: `CMAKE_SYSTEM_NAME=iOS`, arm64, deployment target 17.0, `GGML_METAL=ON`, `GGML_METAL_EMBED_LIBRARY=ON`, `GGML_BLAS=ON`, `GGML_OPENMP=OFF`, `BUILD_SHARED_LIBS=OFF`, Release. |
| D4 | **Engine args = reference CLI** | Android `-c 4096 -t 8 --jinja --cache-ram 0`. iOS `-c 4096 -ngl 99 --jinja --cache-ram 0`. `--cache-ram 0` was added 2026-10-26: the host prompt cache grew the app by 7–17 MB per item on the C51, and turning it off leaves outputs 30/30 identical on the Mac. The plan file carries these args, so no defaults are hidden in code. |
| D5 | **Requests come from the Mac** | HARNESS `bench/export_requests.py` writes `requests.jsonl`: `{item_id, benchmark, capability, language, body}`, where `body` is byte-for-byte what `runner.py` posts. The app never builds prompts. |
| D6 | **Date pinned** | Llama-3.x templates print the device date. Every body carries `chat_template_kwargs.date_string = "26 Jul 2024"` (runner.py and the export both). Per-model kwargs such as `enable_thinking: false` are merged on top from the plan job. |
| D7 | **Packaging = prebuilt native artefacts** | `native/build_android.sh` → `android/app/src/main/jniLibs/arm64-v8a/libfyp_engine.so` (one .so, llama.cpp linked statically, only `fyp_*` exported). `native/build_ios.sh` → `ios/Native/libfyp_engine_all.a` (libtool-merged), force-loaded into Runner via `ios/Flutter/Native.xcconfig`. Dart opens `libfyp_engine.so` on Android and uses `DynamicLibrary.process()` on iOS. No plugin package, no `hook/build.dart` (`docs/research/06-flutter-native.md`). |
| D8 | **Threading** | `fyp_engine_load` starts `server_context::start_loop` on its own native thread. Dart makes blocking calls (`fyp_engine_load`, `fyp_engine_chat`) in a **long-lived worker isolate** (`Isolate.spawn` + `SendPort`) that owns the engine pointer. The UI isolate is never blocked, so the 500 ms metrics sampler keeps running. No per-token callbacks (non-streaming). Cancellation uses `fyp_engine_cancel` (polled by the server's `should_stop`). |
| D9 | **Model switching** | `fyp_engine_free` → `fyp_engine_load` in the same process. This must pass the load→free→load test in `native/engine_cli` on the Mac before it is relied on. If it fails, the fallback is one job per app launch, and the UI says "restart the app for the next job". |
| D10 | **One screen, Riverpod 3 Notifier, hand-written state** | `flutter_riverpod ^3.4.3`, `Notifier` only, `ModelAsync`/`ResultOf`/`ModelFailure` copied into `lib/core/`, no codegen. Bloc, cubit, flavors and VGV counter code are removed. |
| D11 | **Platforms** | Android minSdk 28, arm64-v8a only. iOS 17.0+, iPhone only, portrait. Bundle/application id `com.sohaibalamodi.fypbenchapp` (a new id, so the old native FYPBench app stays installed for parity checks). Team `LH6KSW2982`, entitlement `com.apple.developer.kernel.increased-memory-limit` only. |
| D12 | **Metrics through one MethodChannel** `fyp_bench/device_metrics` | Kotlin and Swift, no plugins. Methods: `deviceInfo`, `snapshot`, `setKeepAwake`. Raw values go native → Dart, and Dart normalises them. Details in §7. |
| D13 | **Transfer** | (a) HTTP upload to the HARNESS receiver (`bench/receive.py`, stdlib) using `dart:io HttpClient`; (b) pull scripts `HARNESS/scripts/app_pull.sh`. No `share_plus`. |
| D14 | **l10n** | ARB with **`app_en.arb` as template** plus `app_ar.arb` carrying every key (house fidelity, about 30 keys), `nullable-getter: false`, output `lib/core/l10n/gen` (ADR 0003). |
| D15 | **Results schema** | Rows match `runner.py` exactly, with `parsed_answer`/`gold`/`correct` added on the Mac by `bench/ingest_app.py`. Provenance goes in a sidecar `<run_id>.meta.json`, raw metric samples in `<run_id>.samples.jsonl` (§6). |
| D16 | **Measurement guards** | Start is refused while charging, or while the charge state cannot be read, unless the "test mode" switch is on (then `notes` records `charging_override`). A charger found connected before a later job stops the run (outside test mode), and a row whose window saw a charger gets `charging` in `notes`. The screen stays on (`setKeepAwake`). Every pending model's SHA-256 is verified once at Start, before any cooldown (cached by path, size and mtime). Before **every** job, the first and a resumed one included, the app cools down until `min_cooldown_s` has passed, the thermal state is nominal and the battery is within 2 °C of its temperature at Start (at most 1800 s more; the outcome is written to the meta), then runs a 30 s idle baseline, and sends one un-logged warm-up request after each model load. |
| D17 | **Location** | The repo lives at `~/Developer/fyp_bench`, outside iCloud Desktop, because Xcode codesign fails on Desktop xattrs. HARNESS has a git-ignored symlink `app → ~/Developer/fyp_bench`. |

## 4. Repository layout

```
fyp_bench/
├── .flutter-version                 3.44.4
├── analysis_options.yaml            very_good_analysis + strict modes + house errors (§9)
├── l10n.yaml
├── pubspec.yaml                     each dependency justified in a comment, plus a "notably absent" block
├── docs/  DESIGN.md · adr/ · research/ · PARITY.md (results of the parity test)
├── native/
│   ├── llama.cpp/                   submodule @5e03bdd
│   ├── engine/
│   │   ├── CMakeLists.txt           add_subdirectory(../llama.cpp) + fyp_engine (+ engine_cli on host)
│   │   ├── fyp_engine.h             C API (§5)
│   │   ├── fyp_engine.cpp
│   │   ├── exports.map / exports.txt  Android version script / iOS exported symbols
│   │   └── engine_cli.cpp           host-only: parity and reload tests on the Mac
│   ├── build_android.sh
│   ├── build_ios.sh
│   └── build_host.sh                Mac build of engine_cli (Metal) for the parity tests
├── android/app/src/main/
│   ├── jniLibs/arm64-v8a/libfyp_engine.so   (build output, git-ignored)
│   └── kotlin/com/sohaibalamodi/fypbenchapp/{MainActivity.kt, DeviceMetricsChannel.kt}
├── ios/
│   ├── Native/libfyp_engine_all.a   (build output, git-ignored)
│   ├── Flutter/Native.xcconfig
│   └── Runner/{AppDelegate.swift, DeviceMetricsChannel.swift, Runner.entitlements, Info.plist}
├── lib/
│   ├── main.dart                    Future<void> main() => bootstrap();
│   ├── bootstrap.dart
│   ├── app/app_fyp_bench.dart
│   ├── core/
│   │   ├── async/model_async.dart   sealed ModelAsync + EmptyReason
│   │   ├── result/result_of.dart    sealed ResultOf + ModelFailure + FailureKind
│   │   ├── clock/provider_clock.dart
│   │   ├── config/model_config.dart --dart-define values (receiver URL default)
│   │   ├── l10n/{app_en.arb, app_ar.arb, l10n.dart, gen/}
│   │   ├── style/{bench_tokens.dart, bench_theme.dart, context_tokens.dart}
│   │   ├── components/{default_*.dart, states/default_loader.dart, states/default_error_state.dart, states/default_empty_state.dart, states/default_async_view.dart}
│   │   ├── ffi/{bindings_fyp_engine.dart, service_engine.dart, helper_engine_isolate.dart}
│   │   └── services/{service_device_metrics.dart, service_metrics_sampler.dart, service_file_store.dart, service_uploader.dart}
│   └── features/bench/
│       ├── models/  model_plan.dart · model_plan_job.dart · model_bench_request.dart · model_result_row.dart · model_run_meta.dart · model_metrics_snapshot.dart · model_metrics_window.dart · model_device_info.dart
│       ├── repo/    repo_bench.dart   (plan/request files, results append/resume, upload)
│       ├── state/   state_bench.dart · notifier_bench.dart (providerBench)  · state_device.dart · notifier_device.dart (providerDevice)
│       └── view/
│           ├── screens/screen_bench.dart
│           └── widgets/ bench_device_card_widget.dart · bench_plan_card_widget.dart · bench_progress_card_widget.dart · bench_results_card_widget.dart
├── test/  mirrors lib/ (+ test/helpers/pump_app.dart, test/house_rules_test.dart)
└── tool/dod.sh                      format → analyze → house rules → test
```

## 5. Native engine C API (`native/engine/fyp_engine.h`)

```c
#define FYP_API __attribute__((visibility("default"))) __attribute__((used))
typedef struct fyp_engine fyp_engine;
// argv[0] is ignored ("llama-server"); the rest is the reference CLI, e.g. -m <abs.gguf> -c 4096 -t 8 --jinja
FYP_API fyp_engine * fyp_engine_load(int32_t argc, const char ** argv, char ** err_out);
// request_json: the exact runner.py body. Returns the /v1/chat/completions response JSON (malloc'd), status in *status_out
FYP_API char *       fyp_engine_chat(fyp_engine * e, const char * request_json, int32_t * status_out);
FYP_API char *       fyp_engine_apply_template(fyp_engine * e, const char * request_json); // {"prompt": ...} parity check
FYP_API char *       fyp_engine_props(fyp_engine * e);   // {"build_info", "n_ctx", "model_path", ...}
FYP_API char *       fyp_engine_info(void);              // {"llama_commit":"5e03bdd","build_flags":"...","engine_version":"1"}
FYP_API char *       fyp_sha256_file(const char * path); // hex digest via llama.cpp vendor/hash, or NULL
FYP_API void         fyp_engine_cancel(fyp_engine * e);
FYP_API void         fyp_engine_free(fyp_engine * e);
FYP_API void         fyp_string_free(char * s);
```

Implementation rules (`docs/research/05-llama-parity.md` §1–7 and Option A):
- `std::call_once`: `setlocale(LC_ALL,"C")`, `common_init()`, `llama_backend_init()`, plus `server_stream_session_manager_start()` if the routes need it.
- Copy `llama_server()`'s post-parse adjustments exactly (`server.cpp` around lines 160–200: `n_parallel<0 → 4 + kv_unified=true`, `kv_unified_per_slot` ctx sizing, `model_alias`). Read the real code at 5e03bdd; never guess.
- Construct the routes before `load_model`, as `server.cpp` does. `start_loop` runs on a dedicated thread with an 8 MiB stack (the reference's main-thread / iOS `ServerController` size).
- `fyp_engine_chat` calls the route handler directly with a `server_http_req` whose `should_stop` reads the cancel flag. Catch `std::exception` and return error JSON plus status. **Never let an exception or `exit()` cross the C boundary.** Validate the model path before calling `common_params_parse`, because a bad argument may call `exit()`.
- Only `fyp_*` symbols are exported: Android `-Wl,--version-script=exports.map -Wl,--exclude-libs,ALL -Wl,-z,max-page-size=16384`; iOS `-Wl,-exported_symbols_list` at app link, or keep the symbols with `__attribute__((used))` + `-force_load`. Verify with `nm`.
- `engine_cli` (host) modes: `chat <model> <requests.jsonl> <out.jsonl> [engine args…]`, `template …`, `reload <model> <n>` (load/free/load n times and chat once each), `info`.

## 6. Data contracts

### 6.1 Inputs (written by HARNESS, read by the app; Android `<external files dir>/fyp_bench/`, iOS `Documents/fyp_bench/`)
```
fyp_bench/
├── plan.json
├── requests/<name>.jsonl            {"item_id","benchmark","capability","language","body":{...runner.py body...}}
├── models/<file>.gguf
└── results/                         written by the app
```
`plan.json`:
```json
{
  "plan_id": "pilot-2026-10-20",
  "platform_engine_args": {"android": ["-c","4096","-t","8","--jinja"], "ios": ["-c","4096","-ngl","99","--jinja"]},
  "min_cooldown_s": 120, "idle_baseline_s": 30, "cooldown_between_items_s": 0,
  "receiver_url": "http://192.168.0.80:8765/upload", "receiver_token": "…",
  "jobs": [
    {"job_id": "llama-3.2-1b-instruct__Q4_K_M", "model": "llama-3.2-1b-instruct", "method": "gguf", "variant": "Q4_K_M",
     "bits": 4, "file": "Llama-3.2-1B-Instruct-Q4_K_M.gguf", "sha256": "…", "requests": "smoke30.jsonl",
     "chat_template_kwargs": {}, "notes": ""}
  ]
}
```
Job kwargs are merged into each body's `chat_template_kwargs` (job wins on key clash; `date_string` comes from the export).

### 6.2 Outputs (`results/`)
- `<run_id>.jsonl`: one row per request, appended and flushed per item, resumable by `item_id`. Keys are **exactly** runner.py's (`run_id, timestamp, platform, device, os_version, runtime, runtime_build, model, method, variant, bits, quant_file_sha256, benchmark, capability, language, item_id, output_text, finish_reason, prompt_tokens, output_tokens, ttft_ms, prefill_tps, decode_tps, wall_s, notes, request_id`), plus the monitor fields: `peak_rss_mb, rss_anon_mb, energy_j, energy_j_current_integral, charge_uah_start, charge_uah_end, thermal_start, thermal_end, battery_pct_start, battery_pct_end, battery_temp_c_start, battery_temp_c_end, low_power_mode, usb_powered, n_samples`. Use `null` where a platform has no value. `runtime` = `"llama.cpp"`, `platform` = `android|ios`. `run_id` = `<yyyyMMdd-HHmmss>-<platform>-<model>-<variant>` (UTC).
- `<run_id>.meta.json`: engine info and props, plan job, device info, app version, idle baseline (mean current, power, temperature), calibration (current unit/sign), charging override, timings of checksum, load and warm-up, and `memory_metric`. Top-level baseline, calibration and timings are the latest session's; `segments` keeps **every** session in order (`started_at`, `first_item_id`, `engine_args`, `idle_baseline`, `calibration`, `timings`, `cooldown` {`waited_s`, `timed_out`, `reference_temp_c`, `temp_start_c`, `temp_end_c`, `thermal_*`, `headroom_*`}, `rows_appended`, `backgrounded_retries`, `backgrounded_rows`, `charging_rows`, `process_peak_rss_mb`). A resume clears the earlier session's `failure` and `finished_at`, and is refused when the engine arguments (ignoring the `-m` path) or the model checksum changed.
- Memory columns are **sampled current memory over the item's window**, never the process high-water mark (VmHWM / `ledger_phys_footprint_peak` only grow and would carry an earlier, larger model's peak into later rows). `peak_rss_mb`: Android VmRSS (includes the mmapped GGUF pages), iOS `phys_footprint` (excludes them). `rss_anon_mb`: Android RssAnon, iOS `phys_footprint`: the column to compare across platforms. `memory_metric` in the meta names the convention (`vm_rss_sampled` / `phys_footprint_sampled`); the lifetime peak is kept per session as `process_peak_rss_mb`.
- `notes` may add `charging` (a charger was seen in the item's window) and `backgrounded` (the item ran into the background twice; the first such reply is always discarded and the item re-run).
- A torn last line of a results file (a kill or a full disk mid-write) is skipped when reading and removed (or newline-terminated, if it is a whole row) before a resumed run appends; a bad line anywhere else is still a format error.
- `<run_id>.samples.jsonl`: every raw metrics sample `{t_ns, …raw fields…}`.

### 6.3 HARNESS additions (Python)
- `bench/request_body.py`: shared `build_body(item, gen_cfg, template_kwargs)` used by `runner.py` and the export (no behaviour drift). Adds the D6 date pin.
- `bench/export_requests.py --benchmarks … --limit N --out requests/<name>.jsonl`.
- `bench/ingest_app.py results/<run_id>.jsonl…`: re-scores with `score.score()`, adds `parsed_answer, gold, correct`, writes `results/raw/<run_id>.jsonl`, and checks the meta and item counts.
- `bench/receive.py --port 8765 --token T --out results/app_inbox/`: stdlib HTTP receiver. Accepts `PUT/POST /upload?name=<file>` only, with `X-Bench-Token`, a filename regex, the JSON validity of every line for `.jsonl`, and an atomic replace. Replies `201 {"bytes", "lines"}`.
- `scripts/app_push.sh <android|ios> <plan.json> [models…]` and `scripts/app_pull.sh <android|ios>`.
- `bench/parity.py a.jsonl b.jsonl`: per-item comparison of `output_text`/`prompt_tokens`/`output_tokens`, reporting the % identical and the first divergences.

## 7. Device metrics (`docs/research/07-device-apis.md`)

`snapshot` returns a flat map (with NaN replaced by null natively):
- Android: `t_ns` (`SystemClock.elapsedRealtimeNanos`), `current_now_raw` (BatteryManager CURRENT_NOW), `charge_counter_uah`, `capacity_pct`, `voltage_mv` and `temp_dc` (sticky ACTION_BATTERY_CHANGED), `plugged` (int), `thermal_status` (API 29+), `thermal_headroom` (API 30+, cached at 1 Hz), and `vm_rss_kb, vm_hwm_kb, rss_anon_kb, rss_file_kb` from `/proc/self/status`.
- iOS: `t_ns` (`clock_gettime_nsec_np(CLOCK_UPTIME_RAW)`), `battery_level` (0–1), `battery_state`, `thermal_state` (0–3), `low_power_mode`, `phys_footprint_b`, `footprint_peak_b`, `available_memory_b` (`os_proc_available_memory`).

`deviceInfo` returns: `platform, model (hw.machine / Build.MODEL), manufacturer, os_version, soc (Build.SOC_MODEL), total_ram_b, cpu_cores`.

`setKeepAwake{enabled}`: `FLAG_KEEP_SCREEN_ON` on Android, `isIdleTimerDisabled` on iOS.

The Dart `ServiceMetricsSampler` polls every 500 ms and skips a tick while the previous call is still in flight. `openWindow`/`closeWindow` take synchronous boundary samples and aggregate a `ModelMetricsWindow`:
- Peaks of the sampled current memory (§6.2).
- Starts and ends, and how many samples saw a charger.
- Android energy: `energy_j` = charge-counter drop × voltage (same as `android_monitor.py`), and `energy_j_current_integral` = trapezoid integral of |I|·V with a calibrated unit (µA if |median idle| ≥ 10000, else mA). A reading with the charge sign (current into the battery) is not integrated; it is skipped like a missing one and `covered_s` shrinks.

## 8. The one screen (`ScreenBench`)

Scrollable column of four cards (DefaultX components, tokens only, directional APIs):
1. **Device:** model, OS, battery % + charging, thermal state (label + colour token), memory now. Refreshes every 2 s while idle.
2. **Plan:** plan id, jobs list (model · variant · requests count · status chip: pending/running/done/failed/skipped), model file present ✓/✗ and size. Empty state when no `plan.json` (instructions to run `app_push.sh`). Error state with retry when the plan or a requests file fails to parse.
3. **Run:**
   - Start, or Stop (confirmation).
   - "Test mode (allow charging)" switch.
   - Overall progress bar plus the current job (i/n) and item (j/m).
   - Phase label (idle baseline / loading model / warm-up / running / cooling down Ns / finished).
   - Last item: id, decode tok/s, seconds.
   - Elapsed time and ETA (per-benchmark mean × remaining).
4. **Results:** run files with row counts; Upload all (receiver URL field prefilled from plan or `--dart-define`); per-file upload status. The pull command is shown as copyable text.

Lifecycle: `NotifierBench` owns an `AppLifecycleListener` (the screen stays declarative). On `AppLifecycleState.paused` the run pauses before the next baseline, load, warm-up or item and resumes on `resumed`, because iOS cannot use Metal in the background. An item that ran partly in the background is discarded and re-run once after resume; a warm-up that failed in the background is retried once. Stop sends no new request once pressed, and the engine re-issues the cancel until the in-flight chat replies. Resume after kill: the next Start continues the incomplete run file by `item_id`; only rows whose `item_id` is in the current requests file count towards the job being done.

Unknowns are never drawn as zero or as a guess: no decode speed reads "speed not reported", time left shows only while running (or 0 once finished), the pull command waits for the device's platform, and a device reading that failed says so with a retry. Upload all is disabled while a run is active and uploads a snapshot copy of each file.

## 9. Quality bar (definition of done)

- `analysis_options.yaml`: `very_good_analysis` (the version in pubspec), `strict-casts`, `strict-inference`, `strict-raw-types`. Errors: `avoid_print`, `always_use_package_imports`, `prefer_const_constructors`, `always_declare_return_types`. On: `public_member_api_docs`, `unawaited_futures`, `avoid_catches_without_on_clauses`, `sort_constructors_first`. Exclude `lib/core/l10n/gen/**`.
- Every Dart file opens with a `///` library doc and `library;`.
- No raw colours, `EdgeInsets`, `Duration` or text styles outside `lib/core/style`; no user-facing literals; directional APIs only. `test/house_rules_test.dart` greps for these.
- Tests: models (parse round-trip + failure), `ModelAsync` and `ResultOf`, the sampler window maths (energy integral, calibration), `RepoBench` (resume, append, plan merge), `NotifierBench` (start guard, progress, cancel, resume) with hand-written Fakes for `ServiceEngine`/`ServiceDeviceMetrics`/`RepoBench`, and widget tests of `ScreenBench` in `en` and `ar` (empty/error/running states). Python: pytest for `request_body`, `export_requests`, `ingest_app`, `receive`, `parity`.
- `tool/dod.sh`: `flutter pub get` → `dart format --set-exit-if-changed .` → `flutter analyze --fatal-infos` → `flutter test` → print the summary. All green before "done".
- Native: `engine_cli` parity on the Mac is **100% identical** to `llama-server` on the 30 smoke requests for Llama 3.2 1B Q4_K_M (written to `docs/PARITY.md`), and reload ×3 passes.
