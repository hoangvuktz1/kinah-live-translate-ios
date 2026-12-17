#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build/llama"
if [[ -s "$out/libkinah.a" && -f "$out/include/llama.h" ]]; then
  xcrun lipo "$out/libkinah.a" -verify_arch arm64
  exit
fi
rev=1579b02545274244eb159d204218d8dfab37baf0
mkdir -p "$out/include"
work=$(mktemp -d "$PWD/build/llama-XXXXXXXX")
mkdir "$work/src"
cd "$work"
curl -fsSL --retry 3 "https://codeload.github.com/ggml-org/llama.cpp/tar.gz/$rev" -o llama.tar.gz
echo "4dbb399c78926173db017bf6305c2293193d6701def327ecb886790ec8016862  llama.tar.gz" | shasum -a 256 -c -
tar xzf llama.tar.gz --strip-components=1 -C src
cmake -S src -B device -G Xcode -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT=iphoneos \
  -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0 \
  -DCMAKE_XCODE_ATTRIBUTE_SUPPORTED_PLATFORMS=iphoneos -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO \
  -DBUILD_SHARED_LIBS=OFF -DLLAMA_BUILD_APP=OFF -DLLAMA_BUILD_COMMON=OFF \
  -DLLAMA_BUILD_EXAMPLES=OFF -DLLAMA_BUILD_TOOLS=OFF -DLLAMA_BUILD_TESTS=OFF \
  -DLLAMA_BUILD_MTMD=OFF -DLLAMA_BUILD_SERVER=OFF -DLLAMA_OPENSSL=OFF \
  -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DGGML_BLAS=OFF -DGGML_METAL=ON \
  -DGGML_METAL_TARGET_OS=ios -DGGML_METAL_EMBED_LIBRARY=ON
cmake --build device --target llama --config Release -j 4 -- -quiet
libs=()
for name in llama ggml ggml-base ggml-cpu ggml-metal; do
  lib=$(find device -type f -name "lib$name.a" -print -quit)
  test -s "$lib" || { echo "Missing lib$name.a"; exit 1; }
  libs+=("$lib")
done
cp src/include/*.h src/ggml/include/*.h "$out/include/"
xcrun libtool -static -o "$out/libkinah.a" "${libs[@]}"
xcrun lipo "$out/libkinah.a" -verify_arch arm64
