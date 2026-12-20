#!/bin/sh
# Rebuilds Resources/AppIcon.icns from the bird in Sources/Murmur/BirdShape.swift.
set -e
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -O -o build/make-icon Sources/Murmur/BirdShape.swift scripts/make-icon/main.swift
rm -rf build/AppIcon.iconset
build/make-icon build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o Resources/AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
