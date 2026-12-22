#!/bin/sh
# Redraws Resources/AppIcon.icns from the app's own orb (scripts/make-icon/main.swift).
# Usage: scripts/make-icon.sh [seconds into the sentence] [settings.json]
# Each run catches a slightly different moment; look at it before committing.
set -e
cd "$(dirname "$0")/.."
WORK="build/icon"
mkdir -p "$WORK/AppIcon.iconset"
# Only the settings themselves, not the part of the file that needs the app.
sed '/^@MainActor/,$d' Sources/Murmur/FlockTuning.swift > "$WORK/FlockTuning.swift"
swiftc -O -o "$WORK/make-icon" "$WORK/FlockTuning.swift" Sources/Murmur/FlockSimulation.swift scripts/make-icon/main.swift
"$WORK/make-icon" "$WORK/AppIcon.iconset" "$@"
iconutil -c icns "$WORK/AppIcon.iconset" -o Resources/AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
