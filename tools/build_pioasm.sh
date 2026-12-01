#!/bin/sh
# Builds the official Raspberry Pi `pioasm` (pico-sdk, pinned commit) into tools/_pioasm/pioasm.
# Needs git, cmake, bison, flex and a C++ compiler.  Usage: sh tools/build_pioasm.sh  ->  prints the binary path.
set -e
SDK_COMMIT=079c6f39023649b154152db30f1d781e884879bc
D="$(cd "$(dirname "$0")" && pwd)/_pioasm"
if [ ! -x "$D/pioasm" ]; then
  mkdir -p "$D" && cd "$D"
  git clone -q --filter=blob:none --no-checkout https://github.com/raspberrypi/pico-sdk sdk
  cd sdk && git sparse-checkout set tools/pioasm && git checkout -q "$SDK_COMMIT"
  cmake -S tools/pioasm -B build -DPIOASM_VERSION_STRING="2.2.0-${SDK_COMMIT%${SDK_COMMIT#???????}}" -DCMAKE_BUILD_TYPE=Release >/dev/null
  cmake --build build -j4 >/dev/null
  cp build/pioasm "$D/pioasm"
fi
echo "$D/pioasm"
