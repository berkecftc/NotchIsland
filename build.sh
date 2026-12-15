#!/bin/zsh
# NotchIsland.app dosyasını bu klasörde oluşturur.
set -euo pipefail
cd "${0:A:h}"
APP=NotchIsland.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
env -u SDKROOT xcrun --sdk macosx swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
    Sources/*.swift -o "$APP/Contents/MacOS/NotchIsland"
codesign --force --sign - "$APP"
echo "Hazır: $APP"
