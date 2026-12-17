#!/bin/zsh
# Builds Release "Daily Log.app" and packages DMG + ZIP + SHA-256 checksums.
#
# Optional environment:
#   VERSION             Release version (default: MARKETING_VERSION from Config/Shared.xcconfig)
#   CODESIGN_IDENTITY   codesign identity (default: ad-hoc "-" from Release.xcconfig)
#   DEVELOPMENT_TEAM    Apple team ID for Developer ID signing
#   CODE_SIGN_STYLE     Manual (default) or Automatic
#   NOTARY_PROFILE      notarytool keychain profile
#   APPLE_ID, APPLE_TEAM_ID, APPLE_APP_PASSWORD
#                       notarytool credentials if NOTARY_PROFILE is not set
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

VERSION="${VERSION:-$(awk -F= '/^MARKETING_VERSION[[:space:]]*=/{gsub(/[[:space:]]/, "", $2); print $2; exit}' Config/Shared.xcconfig)}"
VERSION="${VERSION#v}"
VERSION="${VERSION:-1.0.0}"

APP_NAME="Daily Log"
APP="build/${APP_NAME}.app"
DMG="build/Daily-Log-${VERSION}.dmg"
ZIP="build/Daily-Log-${VERSION}-macOS.zip"
STAGE="build/dmg-stage"

echo "Building Daily Log ${VERSION} (Release)..."

BUILD_ARGS=(
    -project DailyLog.xcodeproj
    -target DailyLog
    -configuration Release
    SYMROOT="$PWD/build/xcode"
    OBJROOT="$PWD/build/xcode/obj"
)
if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    BUILD_ARGS+=("CODE_SIGN_IDENTITY=$CODESIGN_IDENTITY")
fi
if [[ -n "${DEVELOPMENT_TEAM:-}" ]]; then
    BUILD_ARGS+=("DEVELOPMENT_TEAM=$DEVELOPMENT_TEAM")
fi
if [[ -n "${CODE_SIGN_STYLE:-}" ]]; then
    BUILD_ARGS+=("CODE_SIGN_STYLE=$CODE_SIGN_STYLE")
fi
xcodebuild "${BUILD_ARGS[@]}" -quiet

rm -rf "$APP"
cp -R "build/xcode/Release/${APP_NAME}.app" "$APP"

echo "Verifying code signature..."
codesign --verify --deep --strict --verbose=2 "$APP"
codesign -dv --verbose=2 "$APP" 2>&1 | sed -n '1,12p'

# Optional notarization + stapling of the app itself.
NOTARY_ARGS=()
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n "${APPLE_ID:-}" && -n "${APPLE_TEAM_ID:-}" && -n "${APPLE_APP_PASSWORD:-}" ]]; then
    NOTARY_ARGS=(--apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "$APPLE_APP_PASSWORD")
fi

if (( ${#NOTARY_ARGS[@]} > 0 )); then
    echo "Submitting app for notarization..."
    NOTARY_ZIP="build/notarize-app.zip"
    rm -f "$NOTARY_ZIP"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$NOTARY_ZIP"
    xcrun notarytool submit "$NOTARY_ZIP" "${NOTARY_ARGS[@]}" --wait
    xcrun stapler staple "$APP"
    rm -f "$NOTARY_ZIP"
fi

# Clean drag-and-drop DMG.
rm -rf "$STAGE" "$DMG" "$ZIP"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/${APP_NAME}.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"
hdiutil verify -quiet "$DMG"

if (( ${#NOTARY_ARGS[@]} > 0 )); then
    echo "Submitting DMG for notarization..."
    xcrun notarytool submit "$DMG" "${NOTARY_ARGS[@]}" --wait
    xcrun stapler staple "$DMG"
fi

# ZIP of the app bundle.
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

# SHA-256 checksums.
(
    cd build
    shasum -a 256 "Daily-Log-${VERSION}.dmg" > "Daily-Log-${VERSION}.dmg.sha256"
    shasum -a 256 "Daily-Log-${VERSION}-macOS.zip" > "Daily-Log-${VERSION}-macOS.zip.sha256"
)

echo "Packaged:"
echo "  $PWD/$DMG"
echo "  $PWD/$DMG.sha256"
echo "  $PWD/$ZIP"
echo "  $PWD/$ZIP.sha256"
