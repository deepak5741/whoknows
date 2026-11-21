#!/usr/bin/env bash
# Builds Who Knows in release mode and installs it as /Applications/Who Knows.app
# Usage: ./scripts/build-app.sh [--no-install]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Who Knows"
BUILD_DIR="$ROOT/.build/app"
APP="$BUILD_DIR/$APP_NAME.app"

cd "$ROOT"
swift build -c release

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/release/WhoKnows" "$APP/Contents/MacOS/WhoKnows"
cp "Resources/Info.plist" "$APP/Contents/Info.plist"
cp "Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "Resources/AppLogo.png" "$APP/Contents/Resources/AppLogo.png"

# Ad-hoc sign with a FIXED designated requirement (the bundle id).
# Without -r, an ad-hoc signature's requirement is the build's hash, which changes on every
# build, so macOS forgets Screen Recording / Microphone permission after each update
# (the switch stays ON in System Settings but belongs to the old build).
codesign --force --deep --sign - -r='designated => identifier "com.deepakrawat.WhoKnows"' "$APP"
echo "✓ Built $APP"

if [[ "${1:-}" != "--no-install" ]]; then
  pkill -x WhoKnows 2>/dev/null || true
  sleep 0.5
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP" "/Applications/$APP_NAME.app"
  echo "✓ Installed to /Applications/$APP_NAME.app"
fi
