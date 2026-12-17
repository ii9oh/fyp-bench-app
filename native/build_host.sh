#!/usr/bin/env bash
# Build engine_cli for the Mac (Metal) into native/build-host, for the parity and reload tests.
# Flags match the HARNESS reference Mac build (scripts/build_llamacpp.sh, build-mac):
#   Release, arm64, LLAMA_OPENSSL=OFF, LLAMA_BUILD_TESTS=OFF, everything else at llama.cpp
#   defaults (GGML_NATIVE=ON, GGML_METAL=ON + EMBED_LIBRARY, Accelerate BLAS), AppleClang.
# The only difference is static linking (BUILD_SHARED_LIBS=OFF), which does not change numerics.
# Usage: native/build_host.sh            -> native/build-host/engine_cli
set -euo pipefail
cd "$(dirname "$0")"

CMAKE="${CMAKE:-$HOME/myenv/bin/cmake}"
NINJA="${NINJA:-$HOME/myenv/bin/ninja}"
[ -x "$CMAKE" ] || CMAKE=cmake
[ -x "$NINJA" ] || NINJA=ninja

echo "llama.cpp commit: $(git -C llama.cpp rev-parse --short HEAD)"

"$CMAKE" -S engine -B build-host -G Ninja -DCMAKE_MAKE_PROGRAM="$NINJA" \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_C_COMPILER=/usr/bin/cc -DCMAKE_CXX_COMPILER=/usr/bin/c++ \
  -DLLAMA_OPENSSL=OFF -DLLAMA_BUILD_TESTS=OFF
"$CMAKE" --build build-host -j8 --target engine_cli

echo "built: $PWD/build-host/engine_cli"
./build-host/engine_cli info
