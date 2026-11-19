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

# Ad-hoc sign so macOS keeps permission grants tied to this bundle id
codesign --force --deep --sign - "$APP"
echo "✓ Built $APP"

if [[ "${1:-}" != "--no-install" ]]; then
  pkill -x WhoKnows 2>/dev/null || true
  sleep 0.5
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP" "/Applications/$APP_NAME.app"
  echo "✓ Installed to /Applications/$APP_NAME.app"
fi
