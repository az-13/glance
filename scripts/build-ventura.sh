#!/bin/zsh
# Builds Glance for macOS 13+ (Ventura) on this Mac's architecture, signs it, and writes build/Glance.app + build/Glance.dmg.
#
#   scripts/build-ventura.sh                 # signs with your first "Apple Development" identity, or ad-hoc if none
#   SIGN_IDENTITY="-" scripts/build-ventura.sh   # force ad-hoc signing
#
# A stable signing identity matters: macOS ties Camera/Accessibility permission and the login-keychain item to the app's
# signature. With ad-hoc signing every rebuild looks like a new app, so permissions must be granted again.
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$PWD
OUT="$ROOT/build"
DERIVED="$OUT/DerivedData"

if [[ -z "${SIGN_IDENTITY:-}" ]]; then
  SIGN_IDENTITY=$(security find-identity -v -p codesigning | sed -nE 's/.*"(Apple Development: [^"]+)".*/\1/p' | head -1)
  [[ -z "$SIGN_IDENTITY" ]] && SIGN_IDENTITY="-"
fi

if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate --quiet
fi

echo "==> Building (Release)"
xcodebuild -project glance.xcodeproj -scheme glance -configuration Release \
  -derivedDataPath "$DERIVED" build CODE_SIGNING_ALLOWED=NO -quiet

rm -rf "$OUT/Glance.app"
ditto "$DERIVED/Build/Products/Release/glance.app" "$OUT/Glance.app"

echo "==> Signing with: $SIGN_IDENTITY"
codesign --force --options runtime --timestamp=none \
  --entitlements glance/glance.entitlements \
  --sign "$SIGN_IDENTITY" "$OUT/Glance.app"
codesign --verify --strict --verbose=1 "$OUT/Glance.app"

echo "==> Packaging DMG"
STAGE=$(mktemp -d)
ditto "$OUT/Glance.app" "$STAGE/Glance.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$OUT/Glance.dmg"
hdiutil create -quiet -volname Glance -srcfolder "$STAGE" -ov -format UDZO "$OUT/Glance.dmg"
rm -rf "$STAGE"

echo "Done: $OUT/Glance.app and $OUT/Glance.dmg"
