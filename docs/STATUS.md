# FYP Bench — status (2026-10-20)

Integration snapshot after the engine, harness, flutter-core, flutter-feature, platform and parity work. Everything below was run on the Mac (Apple M1, Flutter 3.44.4, Xcode 26.6, NDK 27.0.12077973). **Nothing has run on a phone yet.**

Paths: APP = `~/Developer/fyp_bench`, HARNESS = `~/Desktop/APU/Semester 2/RMCE/final assignment/fyp-bench` (quote it, it has spaces).

## What works

| Area | State | Evidence |
|---|---|---|
| Native engine (`native/engine`, llama.cpp 5e03bdd, server-context in-process) | Done | docs/ENGINE.md: reload ×3, cancel → 499, no `exit()` across the C boundary, peak footprint steady over 6 reloads with mmap off (weights counted; D9 holds on the Mac) |
| Parity, Mac | 100 % identical to `llama-server` on 30 + 60 requests | docs/PARITY.md (`bench.parity` exit 0 on both sets) |
| Android artefact | `libfyp_engine.so`, arm64-v8a only, exactly the 9 `fyp_*` exports | see Verification |
| iOS artefact | `ios/Native/libfyp_engine_all.a` force-loaded; all 9 `_fyp_*` in the Runner binary; Metal embedded | see Verification |
| Flutter app | One screen (Device, Plan, Run, Results cards), Riverpod 3, FFI on a worker isolate, sampler, resume, upload | 198 tests, format and analyze clean |
| Mac ↔ phone contract | HARNESS `export_requests.py` and `make_plan.py` output parse in the app; app rows and meta go through `ingest_app.py` and `summarize.py` | `test/contract/harness_contract_test.dart`, `tool/contract_check.sh` |
| HARNESS | export, plan, push/pull, receiver, ingest, parity | 61 pytest tests pass |

The engine sources (`native/engine/*`, last changed 10:45) are older than both built artefacts (13:39–13:40), and the parity agent did not change `fyp_engine.cpp`. So `native/build_android.sh` and `native/build_ios.sh` did not need to run again for this integration.

## Verification (this session, real output)

### DoD (`tool/dod.sh`, step by step)

A PreToolUse hook in this environment blocks `flutter test` from Bash. So each `tool/dod.sh` step was run on its own, and the tests went through the very_good_cli MCP tool, which runs `flutter test`. The script itself was not run as one command. Run `bash tool/dod.sh` once yourself, or let CI (`.github/workflows/ci.yaml`) run it.

```
flutter pub get                                   Got dependencies!
flutter gen-l10n                                  (no output, ok)
dart format --output=none --set-exit-if-changed lib test
                                                  Formatted 82 files (0 changed)   exit 0
flutter analyze --fatal-infos                     No issues found!                 exit 0
flutter test (per file, optimisation off)         00:15 +198: All tests passed!
very_good test (all files bundled into one)       00:07 +198: All tests passed!
```

Fixed in this pass: `test/core/services/service_file_store_uploader_test.dart` failed in the bundled run (`very_good test` puts every test file in one isolate). A widget test had already installed flutter_test's mock `HttpOverrides`, which answers every request with 400, so the uploader test against a real local `HttpServer` got a 400. The uploader group now lifts `HttpOverrides.global` in its `setUp` and restores it in teardown. Both run modes now pass.

### Release builds

```
flutter build apk --release --target-platform android-arm64
  ✓ Built build/app/outputs/flutter-apk/app-release.apk (28.3MB)
unzip -l app-release.apk | grep '\.so$'
  lib/arm64-v8a/libapp.so  libdartjni.so  libflutter.so  libfyp_engine.so (9573912 B)   # arm64-v8a only
llvm-nm -D --defined-only libfyp_engine.so (from the APK)
  fyp_engine_apply_template fyp_engine_cancel fyp_engine_chat fyp_engine_free fyp_engine_info
  fyp_engine_load fyp_engine_props fyp_sha256_file fyp_string_free
cmp <APK .so> android/app/src/main/jniLibs/arm64-v8a/libfyp_engine.so   → identical

flutter build ios --release
  Automatically signing iOS for device deployment using specified development team in Xcode project: LH6KSW2982
  ✓ Built build/ios/iphoneos/Runner.app (37.4MB)
nm -gU build/ios/iphoneos/Runner.app/Runner | grep ' _fyp_'   → all 9 as T
codesign -d --entitlements - Runner.app                         → com.apple.developer.kernel.increased-memory-limit
codesign -vvv --deep Runner.app                                 → valid on disk; satisfies its Designated Requirement
```

**Watch for this:** the first incremental `flutter build ios` in this session left a stale outer seal. `codesign -v` said `a sealed resource is missing or invalid` (file modified: `Frameworks/App.framework/App`). The App.framework had been rebuilt and re-signed, but Runner.app was not re-sealed. After `rm -rf build/ios`, the rebuild verified clean, and two later incremental builds, one after `touch lib/main.dart`, stayed valid. Before installing, run `codesign -vvv --deep build/ios/iphoneos/Runner.app`. If it fails, run `rm -rf build/ios` and build again.

### Contract cross-check (host side)

The fixtures are real HARNESS output, committed in `test/fixtures/contract/`:

- `requests/contract2.jsonl`: `python -m bench.export_requests --benchmarks gsm8k mmlu --limit 1` (2 requests, sha256 `58ef2cd4…`).
- `requests/smoke30.jsonl`: `--limit 3` (30 requests, sha256 `00014244…`).
- `plan.json`: `scripts/make_plan.py --plan-id contract-2026-10-20 --requests contract2.jsonl --job llama-3.2-1b-instruct Q4_K_M 4 models/spike/Llama-3.2-1B-Instruct-Q4_K_M.gguf`, with a fixed loopback receiver URL and token.
- `engine_responses.jsonl`: the two real `fyp_engine` responses for `gsm8k-263` and `mmlu-107` from the parity run. The response `model` path is cut to the file name.

Running the regeneration again gave byte-identical files (`diff -r` clean).

`test/contract/harness_contract_test.dart` checks three things:

1. All 32 exported requests parse as `ModelBenchRequest`, round-trip unchanged, and carry `date_string = "26 Jul 2024"`.
2. `plan.json` parses as `ModelPlan` and round-trips.
3. The real `NotifierBench` runs the plan from a temporary `fyp_bench/`. The engine is a fake that answers each body with its recorded response, the device channel is a fake, and the file store and repo are real. The check covers:
   - the row keys are in runner order and then the monitor keys;
   - `output_text`, `prompt_tokens` and `output_tokens` match the response, and so do `ttft_ms` and `decode_tps`;
   - the meta has `run_id` and `job.requests`;
   - the samples file exists.

With `--dart-define=FYP_CONTRACT_OUT=<dir>` the test copies the results files out. Then:

```
$ python -m bench.ingest_app /tmp/fyp_contract/out/20261020-090000-android-llama-3.2-1b-instruct-Q4_K_M.jsonl \
    --requests-dir ~/Developer/fyp_bench/test/fixtures/contract/requests --out-dir /tmp/fyp_contract/raw
20261020-090000-android-llama-3.2-1b-instruct-Q4_K_M.jsonl: 2 rows, accuracy 100.0% -> /tmp/fyp_contract/raw/20261020-090000-android-llama-3.2-1b-instruct-Q4_K_M.jsonl
exit 0 (no warnings: meta, row count and samples file all found)

$ python -m bench.summarize /tmp/fyp_contract/raw/20261020-090000-android-llama-3.2-1b-instruct-Q4_K_M.jsonl
platform model                      variant    benchmark         n    acc          95% CI  ttft_ms  dec_tps  wall_s energy_j
android  llama-3.2-1b-instruct      Q4_K_M     gsm8k             1 100.0% [20.7%, 100.0%]      221     33.4     0.0      0.0
android  llama-3.2-1b-instruct      Q4_K_M     mmlu              1 100.0% [20.7%, 100.0%]      262      9.0     0.0      0.0
exit 0
```

The ingested row has `parsed_answer`, `gold` and `correct` right after `output_text`, then the rest of the runner keys and the 15 monitor keys. `wall_s` and `energy_j` are about 0 here because the fake engine answers at once and the fake samples are synthetic.

`tool/contract_check.sh [--regen]` does all of this in one command: regenerate fixtures, run `flutter test test/contract` with the define, then ingest and summarize.

### HARNESS

```
~/myenv/bin/python3 -m pytest -q      61 passed in 8.80s
```

## Known gaps

1. **No on-device run yet.** Untested on hardware:
   - the FFI symbol lookup at run time (`DynamicLibrary.process()` on iOS, opening `libfyp_engine.so` on Android);
   - the metrics channel values;
   - energy, memory and thermal numbers;
   - background and lock behaviour;
   - upload over Wi-Fi;
   - the reload leak check (D9) on each phone: repeat `reload` with `--load-mode none` and watch `/proc/self/maps` (Android) or `footprint` (iOS);
   - the cooldown's 2 °C battery-temperature gate against the C51's real cooling curve.
2. **Device parity** (iOS Metal, Android with `-t 8`) and other model families (thinking, SWA, hybrid) are not tested. Parity is proven only for Mac Metal with Llama 3.2 1B Q4_K_M.
3. **The contract test covers Android rows only.** The fake device is Android, and iOS monitor fields are covered by unit tests only. The real `bench/receive.py` has not been driven by the Dart uploader. The uploader is tested against a Dart server that mimics receive.py's replies, and receive.py has its own pytest tests.
4. **Git, not touched (no commits by rule):**
   - The index pins `native/llama.cpp` at `3bb63cb`, but `5e03bdd` is checked out and every build and parity result uses `5e03bdd`. Fix it with `git add native/llama.cpp` before the first commit.
   - `flutter build ios` auto-migrated `ios/Runner.xcodeproj/project.pbxproj`, `Runner.xcscheme` and `AppFrameworkInfo.plist`. Review them before committing.
5. **Parity evidence lives only in `/tmp/fyp_parity/run2`**, which a reboot clears. Copy it somewhere permanent if it is needed for the write-up. The two responses in `test/fixtures/contract/engine_responses.jsonl` are the only part kept in the repo.
6. **Warnings that do not fail the build:**
   - `jni` (via `path_provider_android`) asks for NDK 28.2; the app stays on 27.0.12077973 per D3.
   - Kotlin Gradle Plugin 2.2.10 is deprecated.
   - Release APKs are signed with the debug key unless `ANDROID_KEYSTORE_*` or `android/key.properties` exists. That is fine for sideloading.
7. **Simulator builds link without the engine**, so FFI fails on the simulator. Use a device.
8. **Template leftovers outside the app code:** `README.md` still describes flavors, and `coverage_badge.svg`, `.github/PULL_REQUEST_TEMPLATE.md` and `dependabot.yaml` are still there.
9. **Things in HARNESS:**
   - `.gitignore` does not ignore the `app` symlink or `results/app_inbox/`.
   - Two `devicectl` details are unconfirmed: whether `copy to` creates missing folders, and the folder layout `copy from` produces. The app creates `Documents/fyp_bench/{models,requests,results}` on first launch, so open it once before pushing.

## Next steps: first on-device run

Run the HARNESS commands from the HARNESS directory with `~/myenv` active (`source ~/myenv/bin/activate`). Run the app commands from `~/Developer/fyp_bench`. Only one model process at a time on the 8 GB Mac.

```bash
# 0. Build (APP). The engine archives are already built; rebuild only if native/engine or llama.cpp changes:
#    native/build_android.sh && native/build_ios.sh
cd ~/Developer/fyp_bench
flutter build apk --release --target-platform android-arm64
flutter build ios --release
codesign -vvv --deep build/ios/iphoneos/Runner.app      # must say "valid on disk"; else rm -rf build/ios and rebuild

# 1. Install, then OPEN THE APP ONCE (it creates fyp_bench/{models,requests,results})
adb install -r build/app/outputs/flutter-apk/app-release.apk          # OUKITEL C51 (ADB_SERIAL / adb -s <serial> if several)
xcrun devicectl list devices
xcrun devicectl device install app --device <udid> build/ios/iphoneos/Runner.app   # iPhone 16 Pro
#   (or: flutter install --release -d <device id>   /   flutter run --release -d <udid> to see logs)

# 2. Requests + plan (HARNESS)
cd "$HOME/Desktop/APU/Semester 2/RMCE/final assignment/fyp-bench"
python -m bench.export_requests --limit 3 --out requests/smoke30.jsonl
export FYP_BENCH_TOKEN=$(python -c 'import secrets; print(secrets.token_urlsafe(16))')
python scripts/make_plan.py --plan-id pilot-2026-10-20 --requests smoke30.jsonl \
  --job llama-3.2-1b-instruct Q4_K_M 4 models/spike/Llama-3.2-1B-Instruct-Q4_K_M.gguf
#   --receiver-url defaults to http://<this Mac's LAN IP>:8765/upload; the token comes from $FYP_BENCH_TOKEN

# 3. Push plan + requests + model (sha256 checked against the plan first; DRY_RUN=1 to preview)
scripts/app_push.sh android plans/pilot-2026-10-20.json models/spike/Llama-3.2-1B-Instruct-Q4_K_M.gguf
scripts/app_push.sh ios     plans/pilot-2026-10-20.json models/spike/Llama-3.2-1B-Instruct-Q4_K_M.gguf   # DEVICE=SOHAIB

# 4. On the phone: unplug, airplane mode (+ Wi-Fi only if uploading), battery 50–90 %, fixed brightness.
#    Plan card shows the job with "model present"; tap Start (test mode switch only for a plugged-in dry run).
#    The run does: idle baseline (30 s) → load → warm-up → items → cooldown (120 s) between jobs.

# 5a. Upload over Wi-Fi: start the receiver, then tap "Upload all" on the Results card
python -m bench.receive --port 8765 --out results/app_inbox/
# 5b. ...or pull with a cable
scripts/app_pull.sh android      # or: scripts/app_pull.sh ios

# 6. Score and summarise
python -m bench.ingest_app results/app_inbox/<run_id>.jsonl          # --allow-partial for a stopped run, --force to overwrite
python -m bench.summarize results/raw/<run_id>.jsonl

# 7. Device parity: the app's output_text/prompt_tokens/output_tokens against the reference rows
python -m bench.parity results/raw/<run_id>.jsonl results/raw/smoke-android.jsonl   # or smoke-ios.jsonl
```

What to check on the first run:

- **Engine:** the `.meta.json` `engine_info.build_info` is `b11434-5e03bdd87` and `engine_props` shows the expected `n_ctx`. The rows have non-null `prompt_tokens` and `decode_tps`.
- **Android metrics:** `peak_rss_mb`, `energy_j` (charge counter) and `battery_temp_c_*` are set, and `n_samples` is at least 2.
- **iOS metrics:** `peak_rss_mb` and `thermal_*` are set, and `energy_j` is null by design.
- **Kill and resume:** kill the app mid-run and start it again. It should resume the same `run_id`, skip the finished `item_id`s and increase `resumes` in the meta.
- **Parity:** step 7. The October smoke references were made before the D6 date pin, so Llama-3.x prompts differ. Re-run `runner.py` against `llama-server` on the same phone for a strict comparison.
