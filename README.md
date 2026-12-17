# FYP Bench

A one-screen Flutter app (iOS and Android) that runs quantized small language models (GGUF, llama.cpp)
**fully on the phone, unplugged**. It replays benchmark requests exported by the Mac harness and records, per
request, the output text, timings, memory, thermal state, battery and (Android) energy. The app does not score
anything: the Mac scores every platform with the same Python scorer.

It was built for the Master of Science in Artificial Intelligence dissertation **Capability-Resolved Benchmarking of
Deployment-Grade Quantization for Small Language Models on Smartphones** (Alamodi Sohaib Mohammed Hasan,
TP140148, Asia Pacific University of Technology & Innovation, 2026). The harness, analysis code and all results
are in the companion repository [`ii9oh/fyp-bench`](https://github.com/ii9oh/fyp-bench).
Thesis: _link to be added_.

Devices used in the study: iPhone 16 Pro (iOS 26, Metal) and OUKITEL C51 (Unisoc T606, Android 14, arm64 CPU).

## How it works

- **Engine.** `native/engine/` wraps llama.cpp's own `server_context` in-process behind a 9-function C API
  (`fyp_engine.h`), called from Dart through `dart:ffi` on a long-lived worker isolate. llama.cpp is the git
  submodule `native/llama.cpp`, pinned at `5e03bdd` (build b11434); the build scripts refuse any other commit.
- **Inputs.** `plan.json` + request files + GGUF models, pushed by the harness (`scripts/app_push.sh`) to
  `<external files dir>/fyp_bench/` (Android) or `Documents/fyp_bench/` (iOS). Model files are checked against
  the SHA-256 in the plan.
- **Outputs.** `results/<run_id>.jsonl` (one row per request), `<run_id>.meta.json` (job, engine build info,
  device) and `<run_id>.samples.jsonl` (500 ms metric samples). Runs resume after an interruption. Results are
  uploaded over Wi-Fi to the harness receiver (`bench/receive.py`) or pulled with `adb pull` /
  `xcrun devicectl`.
- **Design and decisions:** [docs/DESIGN.md](docs/DESIGN.md), ADRs in [docs/adr](docs/adr), engine notes in
  [docs/ENGINE.md](docs/ENGINE.md), background research in [docs/research](docs/research).

## Parity with llama-server

The in-app engine must give the same answers as the `llama-server` binary the harness uses on the Mac. On a
MacBook M1 (Metal), `engine_cli` (the same engine, host build) matched `llama-server` at the same commit
**100 %** on a 30-request and a 60-request set: byte-identical prompts, identical `content`, `finish_reason`,
`prompt_n`, `predicted_n` and `usage` (`bench.parity` exit 0), plus order independence and reload ×3. Details
and raw files: [docs/PARITY.md](docs/PARITY.md), [docs/parity-evidence/](docs/parity-evidence). On the phones,
the app matched `llama-server` on 10/10 designated phone × model pairs (reported in the harness repository,
`results/analysis/MASTER_ANALYSIS.md`).

## Build and run

Prerequisites (versions used): Flutter 3.44.4 (`.flutter-version`), Xcode 26.6, Android NDK 27.0.12077973,
CMake + Ninja. Full instructions: [docs/BUILD.md](docs/BUILD.md).

```bash
git clone --recurse-submodules https://github.com/ii9oh/fyp-bench-app.git
cd fyp-bench-app
git -C native/llama.cpp rev-parse --short HEAD   # 5e03bdd
native/build_android.sh                           # -> android/app/src/main/jniLibs/arm64-v8a/libfyp_engine.so
native/build_ios.sh                               # -> ios/Native/libfyp_engine_all.a
bash tool/dod.sh                                  # pub get, gen-l10n, format, analyze, tests
flutter build apk --release --target-platform android-arm64
flutter build ios --release                       # set your own signing team first (below)
```

iOS signing: the Xcode project is set to the author's Apple development team. Select your own team in Xcode
(Runner → Signing & Capabilities) or change `DEVELOPMENT_TEAM` and the bundle identifier
(`com.sohaibalamodi.*`) before building for a device.

A run on the phone: install and open the app once, push a plan with the harness
(`scripts/app_push.sh android|ios plans/<plan>.json <model.gguf>`), start the run in the app, keep it in the
foreground, then "Upload all" (or pull) and ingest on the Mac (`python -m bench.ingest_app ...`). The step-by-step
protocol is in the harness README and in [docs/STATUS.md](docs/STATUS.md).

`tool/contract_check.sh` checks the Mac ↔ phone file contract against a local checkout of the harness
(`HARNESS=<path to fyp-bench>`).

## Licence

MIT (see [LICENSE](LICENSE)), Copyright (c) 2026 Alamodi Sohaib Mohammed Hasan, for the code written for this
project. Third-party code keeps its own licence: llama.cpp (`native/llama.cpp`, git submodule, MIT, Copyright
the ggml authors) and the Dart/Flutter packages listed in `pubspec.yaml`. No model weights are included; each
model is used under its own licence (see the harness repository).

## Citation

See [CITATION.cff](CITATION.cff), or cite the dissertation:

```bibtex
@mastersthesis{alamodi2026capability,
  author = {Alamodi Sohaib Mohammed Hasan},
  title  = {Capability-Resolved Benchmarking of Deployment-Grade Quantization for Small Language Models on Smartphones},
  school = {Asia Pacific University of Technology \& Innovation},
  type   = {Master of Science in Artificial Intelligence dissertation},
  year   = {2026}
}
```
