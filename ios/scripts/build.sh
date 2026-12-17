#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]] || ! command -v xcodebuild >/dev/null; then
  echo "Building an iPhone IPA requires macOS with Xcode." >&2
  exit 2
fi
app=KinahLiveTranslate
out="$PWD/build"
mkdir -p "$out"
work=$(mktemp -d "$out/run.XXXXXXXX")
ipa="$app-iOS-v1.0.0-unsigned.ipa"
xcodebuild -version
xcrun --sdk macosx clang++ -O2 -std=c++17 KinahLiveTranslate/PCM.cpp Tests/PCMTest.cpp -o "$work/pcm-test"
"$work/pcm-test"
xcrun --sdk iphoneos --show-sdk-version
xcrun --sdk macosx swiftc -parse-as-library KinahLiveTranslate/StorageCheck.swift Tests/StorageSmoke.swift -o "$work/storage-test"
"$work/storage-test"
xcrun --sdk macosx swiftc -parse-as-library KinahLiveTranslate/Journal.swift KinahLiveTranslate/Word.swift Tests/JournalTest.swift -o "$work/journal-test"
python3 Tests/word_check.py "$("$work/journal-test" "$work/check")"
bash scripts/llama.sh
bash scripts/native.sh
xcrun --sdk macosx swiftc -parse-as-library KinahLiveTranslate/Correction.swift Tests/CorrectionTest.swift -o "$work/quality"
"$work/quality"
project=(-project "$app.xcodeproj" -scheme "$app" -configuration Release -derivedDataPath "$work/DerivedData")
xcodebuild "${project[@]}" -resolvePackageDependencies
xcodebuild "${project[@]}" -sdk iphoneos -destination 'generic/platform=iOS' \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
bundle="$work/DerivedData/Build/Products/Release-iphoneos/$app.app"
plutil -lint "$bundle/Info.plist"
xcrun lipo "$bundle/$app" -verify_arch arm64
mkdir "$work/Payload"
ditto --norsrc "$bundle" "$work/Payload/$app.app"
xcrun --sdk macosx swiftc Tests/BundleCheck.swift -o "$work/bundle-test"
"$work/bundle-test" "$work/Payload/$app.app"
(cd "$work" && /usr/bin/zip -q -r -y "$ipa" Payload)
python3 scripts/verify_ipa.py "$work/$ipa"
mv "$work/$ipa" "$out/$ipa"
(cd "$out" && shasum -a 256 "$ipa" | tee "$ipa.sha256" && shasum -a 256 -c "$ipa.sha256")
