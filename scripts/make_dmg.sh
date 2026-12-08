#!/usr/bin/env bash
set -euo pipefail

# Builds a clean drag-to-Applications DMG for Hold.
# Optionally signs with Developer ID and notarizes with Apple notarytool when
# APPLE_SIGNING_IDENTITY (and notary credentials) are exported in the environment.
#
# Usage:
#   bash scripts/make_dmg.sh [path/to/Hold.app] [output.dmg]

APP_PATH="${1:-build/Build/Products/Release/Hold.app}"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_PATH/Contents/Info.plist" 2>/dev/null || echo "1.0.0")
OUT_DMG="${2:-Hold-${VERSION}.dmg}"

if [ ! -d "$APP_PATH" ]; then
  echo "Error: Hold.app not found at $APP_PATH" >&2
  exit 1
fi

# Optional Developer ID signing (set APPLE_SIGNING_IDENTITY="Developer ID Application: Your Name (TEAMID)")
if [ -n "${APPLE_SIGNING_IDENTITY:-}" ]; then
  echo "Signing $APP_PATH with $APPLE_SIGNING_IDENTITY..."
  codesign --force --deep --options runtime --timestamp \
    --sign "$APPLE_SIGNING_IDENTITY" \
    "$APP_PATH"
  codesign --verify --deep --strict --verbose=2 "$APP_PATH"
fi

STAGE_DIR=$(mktemp -d "${TMPDIR:-/tmp}/hold-dmg.XXXXXX")
trap 'rm -rf "$STAGE_DIR"' EXIT

cp -R "$APP_PATH" "$STAGE_DIR/Hold.app"
ln -s /Applications "$STAGE_DIR/Applications"

rm -f "$OUT_DMG"
echo "Creating $OUT_DMG..."
hdiutil create \
  -volname "Hold" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$OUT_DMG"

# Optional DMG signing & Apple notarization
if [ -n "${APPLE_SIGNING_IDENTITY:-}" ]; then
  codesign --force --timestamp --sign "$APPLE_SIGNING_IDENTITY" "$OUT_DMG"
fi

if [ -n "${APPLE_NOTARY_PROFILE:-}" ]; then
  echo "Submitting $OUT_DMG for Apple notarization (profile: $APPLE_NOTARY_PROFILE)..."
  xcrun notarytool submit "$OUT_DMG" --keychain-profile "$APPLE_NOTARY_PROFILE" --wait
  xcrun stapler staple "$OUT_DMG"
  xcrun stapler validate "$OUT_DMG"
elif [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ] && [ -n "${APPLE_APP_PASSWORD:-}" ]; then
  echo "Submitting $OUT_DMG for Apple notarization..."
  xcrun notarytool submit "$OUT_DMG" \
    --apple-id "$APPLE_ID" \
    --team-id "$APPLE_TEAM_ID" \
    --password "$APPLE_APP_PASSWORD" \
    --wait
  xcrun stapler staple "$OUT_DMG"
  xcrun stapler validate "$OUT_DMG"
fi

ls -lh "$OUT_DMG"
echo "Done: $OUT_DMG"
