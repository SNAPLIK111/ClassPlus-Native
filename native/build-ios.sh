#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
cmake -S . -B build-ios -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=16.0 -DCMAKE_OSX_SYSROOT=iphoneos -DCMAKE_BUILD_TYPE=Release
cmake --build build-ios --config Release --target classplus_ai -j 4
archives=()
while IFS= read -r -d '' f; do archives+=("$f"); done < <(find build-ios -type f \( -name 'libclassplus_ai.a' -o -name 'libllama.a' -o -name 'libggml*.a' \) -print0)
test "${#archives[@]}" -ge 3
mkdir -p ../ios/Native
xcrun libtool -static -o ../ios/Native/libclassplus_ai.a "${archives[@]}"
cp src/classplus_ai.h ../ios/Native/
xcrun nm -gU ../ios/Native/libclassplus_ai.a > build-ios/symbols.txt
grep -q '_cp_generate' build-ios/symbols.txt
