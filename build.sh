#!/bin/sh
# Swift 6 with a macOS 15 or newer SDK. SIGN_ID is optional for local builds.
set -eu
cd "$(dirname "$0")"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/GCap"
APP='build/mac录屏助手.app'
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/GCap"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -n "${VERSION:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
cp Resources/AppIcon.icns LICENSE.md "$APP/Contents/Resources/"
if [ -n "${SIGN_ID:-}" ]; then
  codesign --force --options runtime --sign "$SIGN_ID" "$APP"
else
  codesign --force --sign - --identifier local.shilu.gcap \
    --requirements '=designated => identifier "local.shilu.gcap"' "$APP"
fi
codesign --verify --strict "$APP"
printf '%s\n' "Built $APP"
