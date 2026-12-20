#!/bin/bash
# Packs extension/ into build/Murmur.mcpb, a Claude Desktop extension:
# double-click it (or drag it onto Claude Desktop's Settings > Extensions)
# and Claude can drive Murmur. An .mcpb is a zip with manifest.json at its root.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
OUT="build/Murmur.mcpb"
rm -f "$OUT"
(cd extension && zip -qrX "../$OUT" manifest.json server)
echo "Wrote $OUT"
