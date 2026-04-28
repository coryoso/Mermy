#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

"$ROOT_DIR/scripts/build-icon.sh"
xcodegen generate
"$ROOT_DIR/scripts/build-app.sh"
"$ROOT_DIR/scripts/build-mcp.sh"
