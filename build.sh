#!/bin/zsh
# Builds "Daily Log.app" into ./build.
# Usage: ./build.sh [--install | --test | --dmg]
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

case "${1:-}" in
    --dmg)
        shift
        exec ./scripts/package-dmg.sh "$@"
        ;;
    --test)
        shift
        xcodebuild -project DailyLog.xcodeproj -scheme DailyLog -configuration Debug \
            -destination 'platform=macOS' \
            -derivedDataPath "$PWD/build/DerivedData" \
            test "$@"
        exit 0
        ;;
    --install|"") ;;
    *)
        echo "Usage: ./build.sh [--install|--test|--dmg]" >&2
        exit 2
        ;;
esac

xcodebuild -project DailyLog.xcodeproj -target DailyLog -configuration Release \
    SYMROOT="$PWD/build/xcode" OBJROOT="$PWD/build/xcode/obj" -quiet
rm -rf "build/Daily Log.app"
cp -R "build/xcode/Release/Daily Log.app" "build/Daily Log.app"
APP="build/Daily Log.app"

if [[ "${1:-}" == "--install" ]]; then
    pkill -x "Daily Log" 2>/dev/null || true
    rm -rf "/Applications/Daily Log.app"
    cp -R "$APP" /Applications/
    open "/Applications/Daily Log.app"
    echo "/Applications/Daily Log.app"
else
    echo "$PWD/$APP"
fi
