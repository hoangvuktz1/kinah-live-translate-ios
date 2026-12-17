#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD/build/native"
mkdir -p "$root"
cd "$root"
name=sherpa-onnx-v1.12.14-ios-no-tts.tar.bz2
if [[ ! -f "$name" ]]; then
  curl -fLSs --retry 3 "https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.12.14/$name" -o "$name"
fi
echo "540063bb98c5b9b3337acc16a9798f9c1c583d7a13c7e8e748db52a0eb8ee299  $name" | shasum -a 256 -c -
tar -xjf "$name" --strip-components=1
