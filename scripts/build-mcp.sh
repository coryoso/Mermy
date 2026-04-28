#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT="$ROOT_DIR/build/mermy-mcp"

mkdir -p "$ROOT_DIR/build"
xcrun swiftc \
  -O \
  "$ROOT_DIR/Sources/MermyMCP/main.swift" \
  -o "$OUTPUT"

chmod +x "$OUTPUT"
echo "$OUTPUT"
