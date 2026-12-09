#!/bin/zsh
# Makes build/Deck-for-Claude-<version>.dmg for sharing.
# With a "Developer ID Application" certificate it signs for distribution, and with
# NOTARY_PROFILE=<name> (from `xcrun notarytool store-credentials <name>`) it also notarizes.
# Without one the app is signed ad-hoc and each recipient has to approve it once.
set -euo pipefail
cd "${0:A:h}/.."

export VERSION="${VERSION:-0.1.0}"
DEVELOPER_ID="$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ {print $2; exit}')"
export SIGN_ID="${DEVELOPER_ID:--}"  # never ship the personal Apple Development signature
./scripts/build.sh

DMG="build/Deck-for-Claude-$VERSION.dmg"
mkdir -p build/dmg
ditto "build/Deck for Claude.app" "build/dmg/Deck for Claude.app"
ln -s /Applications build/dmg/Applications
cp scripts/READ-ME-FIRST.txt "build/dmg/Read Me First.txt"
hdiutil create -volname "Deck for Claude" -srcfolder build/dmg -format UDZO -quiet "$DMG"
rm -rf build/dmg

if [[ -n "$DEVELOPER_ID" && -n "${NOTARY_PROFILE:-}" ]]; then
  codesign --sign "$DEVELOPER_ID" --timestamp "$DMG"
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
  echo "Notarized: $PWD/$DMG"
else
  echo "Not notarized (recipients approve it once): $PWD/$DMG"
fi
