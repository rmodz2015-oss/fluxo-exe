#!/bin/bash
set -e
cd "$(dirname "$0")"
# Arma las carpetas a partir de los archivos sueltos
mkdir -p Sources Assets.xcassets/AppIcon.appiconset
cp ./*.swift Sources/
cp AppIcon.png Assets.xcassets/AppIcon.appiconset/
echo '{"info":{"version":1,"author":"xcode"}}' > Assets.xcassets/Contents.json
echo '{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"version":1,"author":"xcode"}}' > Assets.xcassets/AppIcon.appiconset/Contents.json
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
xcodebuild -project ReCut.xcodeproj -scheme ReCut -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO build
rm -rf Payload ReCut.ipa && mkdir Payload
cp -R build/Build/Products/Release-iphoneos/ReCut.app Payload/
zip -qr ReCut.ipa Payload && rm -rf Payload
echo "Listo: ReCut.ipa (sin firmar)"
