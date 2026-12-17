#!/usr/bin/env bash
# Build the engine for iOS devices (arm64) and merge it into ios/Native/libfyp_engine_all.a.
#
# Flags are DESIGN.md D3, identical to the HARNESS reference iOS build
# (scripts/ios_deploy.sh, vendor/llama.cpp/build-ios):
#   CMAKE_SYSTEM_NAME=iOS, arm64, deployment target 17.0, sysroot iphoneos, BUILD_SHARED_LIBS=OFF,
#   GGML_METAL=ON, GGML_METAL_EMBED_LIBRARY=ON, GGML_BLAS=ON (Accelerate), GGML_OPENMP=OFF,
#   GGML_NATIVE=OFF, LLAMA_OPENSSL=OFF, Release, AppleClang.
# The merged archive is force-loaded into Runner by ios/Flutter/Native.xcconfig.
#
# The build directory is native/build-ios: the repo lives in ~/Developer, outside iCloud Desktop
# (D17), so codesign never meets File Provider xattrs.
#
# Usage: native/build_ios.sh   -> ios/Native/libfyp_engine_all.a
set -euo pipefail
cd "$(dirname "$0")"

CMAKE="${CMAKE:-$HOME/myenv/bin/cmake}"
NINJA="${NINJA:-$HOME/myenv/bin/ninja}"
[ -x "$CMAKE" ] || CMAKE=cmake
[ -x "$NINJA" ] || NINJA=ninja
BUILD=build-ios
OUT_DIR=../ios/Native
OUT="$OUT_DIR/libfyp_engine_all.a"

die() { echo "build_ios: $*" >&2; exit 1; }

case "$PWD" in "$HOME/Desktop"*) die "do not build under ~/Desktop (iCloud xattrs break codesign)" ;; esac

COMMIT=$(git -C llama.cpp rev-parse --short=7 HEAD)
[ "$COMMIT" = "5e03bdd" ] || die "llama.cpp must be at 5e03bdd (D2), found $COMMIT"
echo "llama.cpp commit: $COMMIT   $(xcodebuild -version | tr '\n' ' ')"

"$CMAKE" -S engine -B "$BUILD" -G Ninja -DCMAKE_MAKE_PROGRAM="$NINJA" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_C_COMPILER=/usr/bin/cc -DCMAKE_CXX_COMPILER=/usr/bin/c++ \
  -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=17.0 \
  -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_MACOSX_BUNDLE=OFF -DBUILD_SHARED_LIBS=OFF \
  -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DGGML_BLAS=ON -DGGML_OPENMP=OFF -DGGML_NATIVE=OFF \
  -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_TESTS=OFF
# Drop old archives first: building fyp_engine re-archives exactly the static libraries it links
# (transitively), so the set merged below can never include a stale or unrelated archive.
# Objects are kept, so this costs only the ar step.
[ -d "$BUILD" ] && find "$BUILD" -name '*.a' -delete
"$CMAKE" --build "$BUILD" -j8 --target fyp_engine

LIBS=()
while IFS= read -r a; do LIBS+=("$a"); done < <(find "$BUILD" -name '*.a' | sort)
[ "${#LIBS[@]}" -gt 1 ] || die "expected libfyp_engine.a plus llama.cpp archives in $BUILD"

mkdir -p "$OUT_DIR"
rm -f "$OUT"
# Same-named members across archives (e.g. two common.cpp.o) are kept; ld64 indexes by offset.
xcrun libtool -static -no_warning_for_no_symbols -o "$OUT" "${LIBS[@]}" 2> >(grep -v 'same member name' >&2)

# --- verify ------------------------------------------------------------------------------------
echo "merged ${#LIBS[@]} archives:"; printf '  %s\n' "${LIBS[@]}"

# 1. every fyp_* entry point from exports.txt is defined in the merged archive
defined=$(nm -gU "$OUT" 2>/dev/null | awk '$3 ~ /^_fyp_/ {print $3}' | sort -u)
expected=$(sort engine/exports.txt)
[ "$defined" = "$expected" ] || { echo "defined:"; echo "$defined"; die "fyp_* symbols differ from engine/exports.txt"; }
echo "fyp_* OK: $(echo "$defined" | wc -l | tr -d ' ') symbols"

# 2. arm64 iOS device objects only (platform 2 = IOS, not the simulator)
platforms=$(otool -l "$OUT" | awk '/LC_BUILD_VERSION/ {f=1} f && /platform/ {print $2; f=0}' | sort -u | tr '\n' ' ')
[ "$platforms" = "2 " ] || die "unexpected platforms in archive: $platforms (want 2 = iOS device)"
lipo -info "$OUT"

# 3. the embedded Metal libraries are present (GGML_METAL_EMBED_LIBRARY=ON). At 5e03bdd ggml-metal
#    embeds one metallib per kernel group (_ggml_metallib_<group>_start/_end), so require at least
#    one, and every _ggml_metallib_* symbol the Metal backend references to be defined.
#    (Output is captured first: `nm | grep -q` under pipefail fails on SIGPIPE.)
nm_all=$(nm "$OUT" 2>/dev/null)
metallib_def=$(echo "$nm_all" | awk '$2 == "S" && $3 ~ /^_ggml_metallib_/ {print $3}' | sort -u)
metallib_ref=$(echo "$nm_all" | awk '$1 == "U" && $2 ~ /^_ggml_metallib_/ {print $2}' | sort -u)
[ -n "$metallib_def" ] || die "embedded Metal library missing"
missing=$(comm -13 <(echo "$metallib_def") <(echo "$metallib_ref"))
[ -z "$missing" ] || die "embedded Metal library symbols referenced but not defined: $missing"
echo "embedded metallibs: $(echo "$metallib_def" | grep -c '_start$') groups"

# 4. the D3 flags really are in the binary (effective CMake cache values, see ENGINE.md)
flags=$(grep -o 'FYP_BUILD_FLAGS "[^"]*"' "$BUILD/gen/fyp_build_config.h" | cut -d'"' -f2)
for f in CMAKE_SYSTEM_NAME=iOS CMAKE_OSX_ARCHITECTURES=arm64 CMAKE_OSX_DEPLOYMENT_TARGET=17.0 \
         BUILD_SHARED_LIBS=OFF GGML_METAL=ON GGML_METAL_EMBED_LIBRARY=ON GGML_BLAS=ON \
         GGML_OPENMP=OFF GGML_NATIVE=OFF LLAMA_OPENSSL=OFF CMAKE_BUILD_TYPE=Release; do
  case " $flags " in *" $f "*) ;; *) die "build flag missing: $f (have: $flags)" ;; esac
done
echo "build flags: $flags"

ls -l "$OUT"
echo "installed: $(cd "$OUT_DIR" && pwd)/libfyp_engine_all.a"
