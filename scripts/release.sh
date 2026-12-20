#!/bin/bash
# Builds a Murmur download that others can open without warnings:
#   build/release/Murmur-<version>.zip  the app, universal, Developer ID
#                                        signed, notarized and stapled
#   build/release/Murmur.mcpb           the Claude Desktop extension
# Nothing is uploaded or published; attaching these to a GitHub release is
# a separate, manual step.
#
# Needs, once (both from an Apple Developer Program membership):
#   1. A "Developer ID Application" certificate in the keychain.
#   2. A notarytool profile in the keychain, made with an app-specific
#      password from appleid.apple.com:
#        xcrun notarytool store-credentials murmur-notary \
#          --apple-id <your Apple ID> --team-id <team ID>
#      (or set NOTARY_PROFILE to another profile's name)
# SKIP_NOTARIZE=1 builds and signs but doesn't notarize, for a dry run.
set -euo pipefail
cd "$(dirname "$0")/.."

IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
    | awk -F'"' '/Developer ID Application/ { print $2; exit }')"
if [ -z "$IDENTITY" ]; then
    echo "error: no \"Developer ID Application\" certificate in the keychain." >&2
    echo "       Create one at developer.apple.com (Certificates), then run this again." >&2
    exit 1
fi
PROFILE="${NOTARY_PROFILE:-murmur-notary}"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)"
OUT="build/release"
ZIP="$OUT/Murmur-$VERSION.zip"

UNIVERSAL=1 SIGN_IDENTITY="$IDENTITY" ./scripts/build.sh
codesign --verify --strict --deep --verbose=2 build/Murmur.app

mkdir -p "$OUT"
rm -f "$ZIP"
ditto -c -k --keepParent build/Murmur.app "$ZIP"

if [ "${SKIP_NOTARIZE:-0}" != "1" ]; then
    echo "Notarizing (this can take a few minutes)..."
    xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
    xcrun stapler staple build/Murmur.app
    rm -f "$ZIP"
    ditto -c -k --keepParent build/Murmur.app "$ZIP"
    spctl --assess --type execute --verbose=2 build/Murmur.app
fi

./scripts/make-extension.sh
cp build/Murmur.mcpb "$OUT/Murmur.mcpb"
echo "Ready in $OUT:"
ls -lh "$OUT"
