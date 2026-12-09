#!/bin/zsh
# Builds "build/Deck for Claude.app" (and a zip). Local use needs no Apple account.
#   SIGN_ID="Developer ID Application: ..."  sign with a specific identity
#   (default: your Apple Development certificate if there is one, else ad-hoc)
set -euo pipefail
cd "${0:A:h}/.."

APP="build/Deck for Claude.app"
VERSION="${VERSION:-0.1.0}"
# Prefer your own development certificate: macOS permissions (App Management) then survive
# rebuilds, which they don't with an ad-hoc signature.
DEV_ID="$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')"
SIGN_ID="${SIGN_ID:-${DEV_ID:--}}"

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/ClaudeDeck" "$APP/Contents/MacOS/ClaudeDeck"
cp "$BIN/deck" "$APP/Contents/Resources/deck"

ICONSET="$(mktemp -d)/AppIcon.iconset"
swift scripts/make-icon.swift "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Deck for Claude</string>
  <key>CFBundleDisplayName</key><string>Deck for Claude</string>
  <key>CFBundleIdentifier</key><string>dev.gopal.ClaudeDeck</string>
  <key>CFBundleExecutable</key><string>ClaudeDeck</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>Claude sign-in links</string>
    <key>CFBundleURLSchemes</key><array><string>claude</string></array>
  </dict></array>
</dict></plist>
PLIST

SIGN_OPTS=()
[[ "$SIGN_ID" == "Developer ID Application"* ]] && SIGN_OPTS=(--options runtime --timestamp)  # notarization needs both
codesign --force --deep $SIGN_OPTS --sign "$SIGN_ID" "$APP/Contents/Resources/deck"
codesign --force --deep $SIGN_OPTS --sign "$SIGN_ID" "$APP"
codesign --verify --deep --strict "$APP"

(cd build && ditto -c -k --keepParent "Deck for Claude.app" "Deck-for-Claude.zip")
echo "Built: $PWD/$APP"
