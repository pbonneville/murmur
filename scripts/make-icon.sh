#!/bin/sh
# Redraws Resources/AppIcon.icns from Murmur's orb mark (Sources/Murmur/OrbMark.swift).
set -e
cd "$(dirname "$0")/.."
WORK="build/icon"
mkdir -p "$WORK/AppIcon.iconset"
swiftc -O -o "$WORK/make-icon" Sources/Murmur/OrbMark.swift scripts/make-icon/main.swift
"$WORK/make-icon" "$WORK/AppIcon.iconset"
iconutil -c icns "$WORK/AppIcon.iconset" -o Resources/AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
