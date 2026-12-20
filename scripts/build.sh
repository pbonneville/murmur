#!/bin/bash
# Builds Murmur and wraps it in build/Murmur.app.
# A real .app bundle is required: macOS grants Screen Recording per app bundle.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
APP="build/Murmur.app"
# Signing identity. A stable certificate keeps the Screen Recording grant
# across rebuilds. Ad-hoc ("-") also works, but macOS asks again after every
# rebuild because the signature changes. Order: $SIGN_IDENTITY if set, else
# the first "Apple Development" certificate in the keychain, else ad-hoc.
if [ -z "${SIGN_IDENTITY:-}" ]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
        | awk -F'"' '/Apple Development/ { print $2; exit }')"
fi
if [ -z "$SIGN_IDENTITY" ]; then
    SIGN_IDENTITY="-"
    echo "warning: no Apple Development certificate found, signing ad-hoc." >&2
    echo "         Screen Recording permission will reset on every rebuild." >&2
fi

# UNIVERSAL=1 builds for both Apple silicon and Intel (for sharing).
ARCH_FLAGS=()
if [ "${UNIVERSAL:-0}" = "1" ]; then ARCH_FLAGS=(--arch arm64 --arch x86_64); fi
swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN="$(swift build -c "$CONFIG" ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)/Murmur"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Murmur"
cp Resources/Info.plist "$APP/Contents/Info.plist"

# A Developer ID build (for sharing) needs the hardened runtime and a secure
# timestamp, or Apple's notary service rejects it.
SIGN_FLAGS=()
case "$SIGN_IDENTITY" in "Developer ID Application"*) SIGN_FLAGS=(--options runtime --timestamp) ;; esac
codesign --force --sign "$SIGN_IDENTITY" ${SIGN_FLAGS[@]+"${SIGN_FLAGS[@]}"} --identifier com.paulbonneville.Murmur "$APP"
echo "Built: $APP (signed with: $SIGN_IDENTITY)"
