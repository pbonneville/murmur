#!/bin/bash
# Builds Murmur and wraps it in build/Murmur.app.
# A real .app bundle is required: macOS grants Screen Recording per app bundle.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
APP="build/Murmur.app"
# Set SIGN_IDENTITY to a stable code-signing identity to keep the Screen
# Recording grant across rebuilds. "-" (ad-hoc) works, but macOS may ask again
# after each rebuild because the signature changes.
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Murmur"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Murmur"
cp Resources/Info.plist "$APP/Contents/Info.plist"

codesign --force --sign "$SIGN_IDENTITY" --identifier com.paulbonneville.Murmur "$APP"
echo "Built: $APP"
