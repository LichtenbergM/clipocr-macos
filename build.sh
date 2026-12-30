#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
app="$PWD/build/ClipOCR.app"
contents="$app/Contents"
iconset="$PWD/build/AppIcon.iconset"
mkdir -p "$contents"/{MacOS,Helpers,Resources} "$iconset" build/module-cache
flags=(-swift-version 5 -O -target arm64-apple-macos14.0 -module-cache-path "$PWD/build/module-cache")

xcrun swiftc $flags -framework AppKit -framework SwiftUI -framework Carbon -framework ServiceManagement \
  Sources/{App,GlobalShortcut,SetupModel,SetupView,Selection,Models,WorkerClient,Recognition,main}.swift \
  -o "$contents/MacOS/ClipOCR"
xcrun swiftc $flags -framework Vision -framework CoreImage \
  Sources/{Models,OCR,WorkerClient}.swift Worker/main.swift -o "$contents/Helpers/ClipOCRWorker"

cp Info.plist "$contents/Info.plist"
cp LICENSE "$contents/Resources/LICENSE"
cp fixtures/small-dark.png "$contents/Resources/Warmup.png"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" Resources/AppIcon.png --out "$iconset/icon_${size}x${size}.png" >/dev/null
  sips -z "$((size*2))" "$((size*2))" Resources/AppIcon.png --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$contents/Resources/AppIcon.icns"

codesign --force --sign - --identifier app.clipocr.mac.worker "$contents/Helpers/ClipOCRWorker"
codesign --force --sign - --identifier app.clipocr.mac "$app"
codesign --verify --deep --strict "$app"
echo "Built $app"
