#!/bin/bash
set -e
cd "$(dirname "$0")"
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
xcodebuild -project ReCut.xcodeproj -scheme ReCut -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
rm -rf Payload ReCut.ipa && mkdir Payload
cp -R build/Build/Products/Release-iphoneos/ReCut.app Payload/
zip -qr ReCut.ipa Payload && rm -rf Payload
echo "Listo: ReCut.ipa (sin firmar)"
