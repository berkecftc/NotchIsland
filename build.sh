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
# Sabit bir sertifika, macOS izinlerinin (ör. Spotify'ı kontrol etme) güncellemelerden sonra da
# korunmasını sağlar. Kendi kendine imzalı olabilir; anahtar zincirinde yoksa geçici imza kullanılır.
IDENTITY_NAME="${SIGN_IDENTITY:-Kadraj Local Signing}"
IDENTITY=$(security find-identity -p codesigning 2>/dev/null | awk -v name="\"$IDENTITY_NAME\"" 'index($0, name) { print $2; exit }')
if [[ -n "$IDENTITY" ]]; then
    codesign --force --sign "$IDENTITY" "$APP"
    echo "İmza: $IDENTITY_NAME"
else
    codesign --force --sign - "$APP"
    echo "İmza: geçici (anahtar zincirinde \"$IDENTITY_NAME\" yok)"
fi
echo "Hazır: $APP"
