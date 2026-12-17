# Building FYP Bench

> Implements DESIGN.md D3, D7, D11, D12 and §7. The engine itself is described in `docs/ENGINE.md`.
> Every command below is run from the repo root, `~/Developer/fyp_bench`. The repo lives outside iCloud Desktop (D17), because codesign fails on Desktop's File Provider xattrs. Never build iOS outputs under `~/Desktop`.

## 0. Prerequisites

| Tool | Version / path |
|---|---|
| Flutter | 3.44.4 (`.flutter-version`, via FVM; `flutter` on `PATH`) |
| CMake + Ninja | `~/myenv/bin/cmake` 4.4.4, `~/myenv/bin/ninja` (pip; Homebrew is Intel under Rosetta, so avoid it) |
| Android NDK | `~/Library/Android/sdk/ndk/27.0.12077973` (the script refuses any other revision) |
| Xcode | 26.6, signed in with team `LH6KSW2982` |
| llama.cpp | submodule `native/llama.cpp` at `5e03bdd` (both scripts refuse any other commit) |

```bash
git submodule update --init native/llama.cpp
git -C native/llama.cpp rev-parse --short HEAD     # 5e03bdd
```

Build only one native target at a time on the 8 GB M1: each script compiles with `-j8`.

## 1. Native engine

The three scripts share `native/engine/CMakeLists.txt`. Each one passes the D3 flags explicitly, and `fyp_engine_info()` records the effective CMake values at configure time.

| Script | Build dir (git-ignored) | Output (git-ignored) |
|---|---|---|
| `native/build_host.sh` | `native/build-host/` | `native/build-host/engine_cli` (Mac, parity and reload tests) |
| `native/build_android.sh` | `native/build-android/` | `android/app/src/main/jniLibs/arm64-v8a/libfyp_engine.so` (stripped); unstripped copy stays in `native/build-android/libfyp_engine.so` |
| `native/build_ios.sh` | `native/build-ios/` | `ios/Native/libfyp_engine_all.a` |

Re-run a script only when `native/engine/*` or the llama.cpp commit changes. `flutter clean` does not touch these outputs.

### 1.1 Android: `native/build_android.sh`

```bash
native/build_android.sh
```

It configures with exactly these flags:
```
-DCMAKE_BUILD_TYPE=Release
-DCMAKE_TOOLCHAIN_FILE=$NDK/build/cmake/android.toolchain.cmake    # NDK 27.0.12077973
-DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-28 -DANDROID_STL=c++_static
-DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16
-DGGML_OPENMP=OFF -DGGML_LLAMAFILE=OFF -DGGML_CPU_KLEIDIAI=OFF
-DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_TESTS=OFF
```
These are the HARNESS reference flags (`scripts/build_llamacpp.sh`). `GGML_CPU_KLEIDIAI=OFF` and `c++_static` are the reference defaults, stated explicitly here.

It then builds `--target fyp_engine` and strips the result with the NDK's `llvm-strip --strip-unneeded` into `jniLibs/arm64-v8a/`. The script fails unless all of these checks pass on the installed `.so`:
1. `llvm-nm -D --defined-only` lists exactly the 9 names in `native/engine/exports.txt` (no other dynamic export).
2. `llvm-readelf -d`: no `libc++_shared.so` in `NEEDED`.
3. `llvm-readelf -l`: every `LOAD` segment is aligned to `0x4000` (16 KB pages).
4. The recorded build flags contain every D3 flag.

### 1.2 iOS: `native/build_ios.sh`

```bash
native/build_ios.sh
```

It configures with exactly these flags (AppleClang `/usr/bin/cc`, `/usr/bin/c++`):
```
-DCMAKE_BUILD_TYPE=Release
-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0
-DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_MACOSX_BUNDLE=OFF -DBUILD_SHARED_LIBS=OFF
-DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DGGML_BLAS=ON -DGGML_OPENMP=OFF -DGGML_NATIVE=OFF
-DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_TESTS=OFF
```
These are the HARNESS reference iOS flags (`scripts/ios_deploy.sh`, `vendor/llama.cpp/build-ios`), with `GGML_BLAS=ON` stated explicitly (it was the Apple default there).

It then builds `--target fyp_engine` and merges `libfyp_engine.a` with every llama.cpp archive it links into `ios/Native/libfyp_engine_all.a`, using `xcrun libtool -static`. Old archives are deleted before the build, so only the archives this build links are merged. The script fails unless:
1. `nm -gU` on the merged archive defines exactly the 9 `_fyp_*` names in `exports.txt`.
2. Every object is built for platform 2 (iOS device, not the simulator), arm64.
3. The embedded Metal libraries are present. At `5e03bdd` ggml-metal embeds one metallib per kernel group (`_ggml_metallib_<group>_start`/`_end`, 35 groups), so the script requires at least one and checks that every `_ggml_metallib_*` symbol the Metal backend references is defined in the archive.
4. The recorded build flags contain every D3 flag.

## 2. Android app

Settings (`android/app/build.gradle.kts`, `AndroidManifest.xml`):
- `applicationId` `com.sohaibalamodi.fypbenchapp`, label "FYP Bench", `minSdk 28`, `ndkVersion "27.0.12077973"`, `abiFilters arm64-v8a`.
- `android/gradle.properties` sets `disable-abi-filtering=true`. Without it the Flutter Gradle plugin resets `abiFilters` to `armeabi-v7a, arm64-v8a, x86_64`, and plugin libraries (`libdartjni.so` from `jni`, pulled in by `path_provider`) for those ABIs land in the APK.
- `INTERNET` in the **main** manifest (the template only had it in debug and profile).
- `res/xml/network_security_config.xml` allows cleartext HTTP. The upload goes to the Mac receiver over the LAN (D13). A network security config cannot express IP ranges, so cleartext is allowed app-wide; the app has no other traffic, and `dart:io` does not consult this file anyway.
- Portrait only (`android:screenOrientation="portrait"`).
- `extractNativeLibs` is **not** set: with minSdk 28, AGP stores the `.so` uncompressed and page-aligned in the APK, and loads it from there.
- `MainActivity.configureFlutterEngine` registers `DeviceMetricsChannel` (§4).

```bash
native/build_android.sh                                         # once, or after engine changes
flutter build apk --release --target-platform android-arm64
unzip -lv build/app/outputs/flutter-apk/app-release.apk | grep -E 'lib/arm64-v8a/'
#   lib/arm64-v8a/libfyp_engine.so must be listed, with method "Stored" (uncompressed)
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Release signing: `android/app/build.gradle.kts` uses the `ANDROID_KEYSTORE_*` environment variables or `android/key.properties` when present. Without either, the release build is signed with the debug key (the app is sideloaded with `adb`, never published), so `flutter build apk --release` always gives an installable APK. The template version failed at `:app:packageRelease` with `SigningConfig "release" is missing required property "storeFile"`.

Gradle prints two warnings that do not fail the build: the `jni` plugin asks for NDK 28.2.13676358 (the app keeps 27.0.12077973 per D3; the prebuilt engine does not use Gradle's NDK), and the Kotlin Gradle Plugin migration notice.

## 3. iOS app

Settings:
- `ios/Runner/Runner.entitlements` contains only `com.apple.developer.kernel.increased-memory-limit` (D11). `CODE_SIGN_ENTITLEMENTS` and `CODE_SIGN_STYLE = Automatic` are set on the Runner target in all three configurations, with `DEVELOPMENT_TEAM = LH6KSW2982`.
- `Info.plist`:
  - `NSLocalNetworkUsageDescription`, and `NSAppTransportSecurity` → `NSAllowsLocalNetworking`, for the LAN upload.
  - `UIFileSharingEnabled` and `LSSupportsOpeningDocumentsInPlace`, so `Documents/fyp_bench/` shows in Finder and the Files app.
  - Portrait only. The deployment target is 17.0 and `TARGETED_DEVICE_FAMILY = 1` (iPhone only), both in the project.
- `ios/Flutter/Native.xcconfig` is `#include`d by `Debug.xcconfig` and `Release.xcconfig`. The Profile configuration uses `Release.xcconfig`, so it gets it too. It sets:
  ```
  OTHER_LDFLAGS[sdk=iphoneos*] = $(inherited) -force_load "$(PROJECT_DIR)/Native/libfyp_engine_all.a" -lc++ -framework Metal -framework MetalKit -framework Foundation -framework Accelerate
  STRIP_STYLE = non-global
  DEAD_CODE_STRIPPING = NO
  ```
  - `-force_load` is needed because nothing in Runner references `fyp_*`; Dart reaches the symbols through `DynamicLibrary.process()`.
  - `STRIP_STYLE = non-global` stops the Release strip from removing the global `fyp_*` symbols.
  - The flags apply to device SDK builds only, because the archive is iphoneos/arm64. A simulator build links without the engine, so FFI calls fail there at run time.
- `AppDelegate.didInitializeImplicitFlutterEngine` creates `DeviceMetricsChannel` on `engineBridge.applicationRegistrar.messenger()`. This is the Flutter 3.44 UIScene / implicit-engine template: the scene creates the engine, so app-level channels are registered in this callback, not in `didFinishLaunching`.

```bash
native/build_ios.sh                                             # once, or after engine changes
flutter build ios --release
nm -gU build/ios/iphoneos/Runner.app/Runner | grep ' _fyp_'     # must list all 9 fyp_* symbols
```

If `flutter build ios` stops at signing because the new bundle id has no provisioning profile yet, let Xcode create it:
```bash
xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner -configuration Release \
  -destination generic/platform=iOS \
  -derivedDataPath ~/Library/Developer/Xcode/DerivedData/fyp_bench \
  -allowProvisioningUpdates build
nm -gU ~/Library/Developer/Xcode/DerivedData/fyp_bench/Build/Products/Release-iphoneos/Runner.app/Runner | grep ' _fyp_'
```
Once the profile exists, `flutter build ios --release` and `flutter run --release` work without the flag.

Install and run on the iPhone:
```bash
xcrun devicectl list devices
flutter run --release -d <udid>          # or: xcrun devicectl device install app --device <udid> build/ios/iphoneos/Runner.app
```

## 4. `fyp_bench/device_metrics` channel (D12, §7)

Kotlin `android/app/src/main/kotlin/com/sohaibalamodi/fypbenchapp/DeviceMetricsChannel.kt` and Swift `ios/Runner/DeviceMetricsChannel.swift`. The channel sends raw values; anything the platform cannot provide is sent as `null` (NaN, `Int.MIN_VALUE`, missing intent extras), never NaN.

| Method | Android | iOS |
|---|---|---|
| `deviceInfo` | `platform`="android", `model` (`Build.MODEL`), `manufacturer`, `os_version` (`Build.VERSION.RELEASE`), `soc` (`Build.SOC_MODEL`, API 31+, else `Build.HARDWARE`), `total_ram_b`, `cpu_cores` | `platform`="ios", `model` (`hw.machine`, e.g. `iPhone17,1`), `manufacturer`="Apple", `os_version`, `soc`=null, `total_ram_b`, `cpu_cores` |
| `snapshot` | `t_ns` (`elapsedRealtimeNanos`), `current_now_raw`, `charge_counter_uah`, `capacity_pct` (BatteryManager properties), `voltage_mv`, `temp_dc` (deci-°C), `plugged` (int, 0 = battery) from the sticky `ACTION_BATTERY_CHANGED`, `thermal_status` (API 29+), `thermal_headroom` (API 30+, cached at 1 Hz), `vm_rss_kb`, `vm_hwm_kb`, `rss_anon_kb`, `rss_file_kb` (`/proc/self/status`) | `t_ns` (`clock_gettime_nsec_np(CLOCK_UPTIME_RAW)`), `battery_level` (0–1), `battery_state` (0 unknown, 1 unplugged, 2 charging, 3 full), `thermal_state` (0–3), `low_power_mode`, `phys_footprint_b`, `footprint_peak_b` (`task_info(TASK_VM_INFO)`), `available_memory_b` (`os_proc_available_memory`) |
| `setKeepAwake {enabled: bool}` | `FLAG_KEEP_SCREEN_ON` add/clear | `UIApplication.shared.isIdleTimerDisabled` |

Errors: a missing `enabled` returns `bad_args`; an exception in a handler returns `native_error` on Android; an unknown method returns not-implemented.

## 5. Verification record (2026-10-20, Mac M1, Xcode 26.6, Flutter 3.44.4)

| Command | Result |
|---|---|
| `native/build_android.sh` | exit 0. `exports OK: 9 fyp_* symbols`; `NEEDED: libc.so libdl.so libm.so` (`liblog.so` added since the logcat sink, ENGINE.md §6); `LOAD alignment: 0x4000`; flags include `ANDROID_NDK_REVISION=27.0.12077973 ANDROID_PLATFORM=android-28 GGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16 GGML_OPENMP=OFF GGML_LLAMAFILE=OFF GGML_CPU_KLEIDIAI=OFF LLAMA_OPENSSL=OFF`. Stripped `.so` 9,573,912 bytes. |
| `native/build_ios.sh` | exit 0. 13 archives merged; `fyp_* OK: 9 symbols`; `arm64`, platform 2 only; `embedded metallibs: 35 groups`; flags include `CMAKE_SYSTEM_NAME=iOS CMAKE_OSX_DEPLOYMENT_TARGET=17.0 BUILD_SHARED_LIBS=OFF GGML_METAL=ON GGML_METAL_EMBED_LIBRARY=ON GGML_BLAS=ON GGML_OPENMP=OFF`. Archive 28,931,520 bytes. |
| `flutter build apk --release --target-platform android-arm64` | `Built build/app/outputs/flutter-apk/app-release.apk (28.3MB)`. `unzip -lv`: only `lib/arm64-v8a/` (`libapp.so`, `libdartjni.so`, `libflutter.so`, `libfyp_engine.so` 9,573,912 Stored). The packaged `.so` is byte-identical to `jniLibs/`. `zipalign -c -P 16`: `libfyp_engine.so (OK)`. `aapt2 dump badging`: `minSdkVersion:'28'`, `native-code: 'arm64-v8a'`, label "FYP Bench", `INTERNET`; manifest has `screenOrientation=1` (portrait), `networkSecurityConfig`, `extractNativeLibs=false`. `apksigner verify`: OK (debug key). |
| `flutter build ios --release` | `Built build/ios/iphoneos/Runner.app (37.4MB)`, automatic signing with team LH6KSW2982 (no `-allowProvisioningUpdates` was needed). `nm -gU Runner` lists all 9 `_fyp_*` as `T`. `codesign -d --entitlements`: `com.apple.developer.kernel.increased-memory-limit => true` (plus the signing-added `application-identifier`, `team-identifier`, `get-task-allow`). `otool -L`: `libc++`, Metal, MetalKit, Foundation, Accelerate. Info.plist: `MinimumOSVersion 17.0`, `UIDeviceFamily [1]`, portrait only, `UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace`, `NSAllowsLocalNetworking`, `NSLocalNetworkUsageDescription`. The binary contains `DeviceMetricsChannel` and the `fyp_bench/device_metrics` channel name. |

Not yet verified on hardware: installing and running on the iPhone 16 Pro and the OUKITEL C51 (channel values, `DynamicLibrary.process()` / `open('libfyp_engine.so')` at run time).
