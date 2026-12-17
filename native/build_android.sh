#!/usr/bin/env bash
# Build libfyp_engine.so for Android arm64-v8a and install it into the app's jniLibs.
#
# Flags are DESIGN.md D3, identical to the HARNESS reference Android build
# (scripts/build_llamacpp.sh, vendor/llama.cpp/build-android):
#   NDK 27.0.12077973, android-28, arm64-v8a, GGML_NATIVE=OFF,
#   GGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16, GGML_OPENMP=OFF, GGML_LLAMAFILE=OFF,
#   GGML_CPU_KLEIDIAI=OFF, LLAMA_OPENSSL=OFF, Release.
# llama/ggml/common/server-context are linked statically into one .so (c++_static, PIC);
# only the fyp_* C API is exported (exports.map + --exclude-libs,ALL), 16 KB page alignment.
#
# Usage: native/build_android.sh
#   -> native/build-android/libfyp_engine.so                    (unstripped, for symbolication)
#   -> android/app/src/main/jniLibs/arm64-v8a/libfyp_engine.so  (stripped, packaged by Gradle)
set -euo pipefail
cd "$(dirname "$0")"

NDK="${ANDROID_NDK:-$HOME/Library/Android/sdk/ndk/27.0.12077973}"
CMAKE="${CMAKE:-$HOME/myenv/bin/cmake}"
NINJA="${NINJA:-$HOME/myenv/bin/ninja}"
[ -x "$CMAKE" ] || CMAKE=cmake
[ -x "$NINJA" ] || NINJA=ninja
LLVM_BIN="$NDK/toolchains/llvm/prebuilt/darwin-x86_64/bin"
BUILD=build-android
OUT=../android/app/src/main/jniLibs/arm64-v8a

die() { echo "build_android: $*" >&2; exit 1; }

[ -f "$NDK/source.properties" ] || die "NDK not found at $NDK"
NDK_REV=$(awk -F' = ' '/Pkg.Revision/ {print $2}' "$NDK/source.properties")
[ "$NDK_REV" = "27.0.12077973" ] || die "NDK must be 27.0.12077973 (D3), found $NDK_REV"

COMMIT=$(git -C llama.cpp rev-parse --short=7 HEAD)
[ "$COMMIT" = "5e03bdd" ] || die "llama.cpp must be at 5e03bdd (D2), found $COMMIT"
echo "llama.cpp commit: $COMMIT   NDK: $NDK_REV"

"$CMAKE" -S engine -B "$BUILD" -G Ninja -DCMAKE_MAKE_PROGRAM="$NINJA" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" \
  -DANDROID_ABI=arm64-v8a -DANDROID_PLATFORM=android-28 -DANDROID_STL=c++_static \
  -DGGML_NATIVE=OFF -DGGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16 \
  -DGGML_OPENMP=OFF -DGGML_LLAMAFILE=OFF -DGGML_CPU_KLEIDIAI=OFF \
  -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_TESTS=OFF
"$CMAKE" --build "$BUILD" -j8 --target fyp_engine

SO="$BUILD/libfyp_engine.so"
mkdir -p "$OUT"
"$LLVM_BIN/llvm-strip" --strip-unneeded -o "$OUT/libfyp_engine.so" "$SO"

# --- verify the installed artefact -----------------------------------------------------------
LIB="$OUT/libfyp_engine.so"

# 1. exported (dynamic, defined) symbols are exactly the fyp_* C API in exports.txt
expected=$(sed 's/^_//' engine/exports.txt | sort)
exported=$("$LLVM_BIN/llvm-nm" -D --defined-only --format=just-symbols "$LIB" | sort)
if [ "$exported" != "$expected" ]; then
  echo "expected:"; echo "$expected"; echo "exported:"; echo "$exported"
  die "exported symbols differ from engine/exports.txt"
fi
echo "exports OK: $(echo "$exported" | wc -l | tr -d ' ') fyp_* symbols"

# 2. no libc++_shared (llama.cpp and the STL are static)
needed=$("$LLVM_BIN/llvm-readelf" -d "$LIB" | awk '/NEEDED/ {print $NF}' | tr -d '[]' | sort | tr '\n' ' ')
case "$needed" in *c++_shared*) die "libc++_shared.so is NEEDED: $needed" ;; esac
echo "NEEDED: $needed"

# 3. every LOAD segment aligned to 16 KB (Android 15+ 16 KB page devices)
bad_align=$("$LLVM_BIN/llvm-readelf" -lW "$LIB" | awk '$1 == "LOAD" && $NF != "0x4000"')
[ -z "$bad_align" ] || die "LOAD segments not 16 KB aligned: $bad_align"
echo "LOAD alignment: 0x4000"

# 4. the D3 flags really are in the binary (effective CMake cache values, see ENGINE.md)
flags=$(grep -o 'FYP_BUILD_FLAGS "[^"]*"' "$BUILD/gen/fyp_build_config.h" | cut -d'"' -f2)
for f in GGML_NATIVE=OFF GGML_CPU_ARM_ARCH=armv8.2-a+dotprod+fp16 GGML_OPENMP=OFF \
         GGML_LLAMAFILE=OFF GGML_CPU_KLEIDIAI=OFF LLAMA_OPENSSL=OFF CMAKE_BUILD_TYPE=Release \
         ANDROID_ABI=arm64-v8a ANDROID_PLATFORM=android-28 ANDROID_STL=c++_static; do
  case " $flags " in *" $f "*) ;; *) die "build flag missing: $f (have: $flags)" ;; esac
done
echo "build flags: $flags"

ls -l "$SO" "$LIB"
echo "installed: $(cd "$OUT" && pwd)/libfyp_engine.so"
