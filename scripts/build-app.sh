#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/Mermy.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
MERMAID_SOURCE="$ROOT_DIR/Resources/mermaid.min.js"
ICON_SOURCE="$ROOT_DIR/Resources/AppIcon.icns"
ICON_BUNDLE_SOURCE="$ROOT_DIR/Resources/AppIcon.icon"

if [[ ! -f "$MERMAID_SOURCE" ]]; then
  echo "Missing $MERMAID_SOURCE. Restore the vendored Mermaid asset before building." >&2
  exit 1
fi

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$ROOT_DIR/Sources/Mermy/Info.plist" "$CONTENTS_DIR/Info.plist"
cp "$MERMAID_SOURCE" "$RESOURCES_DIR/mermaid.min.js"
if [[ -f "$ICON_SOURCE" ]]; then
  cp "$ICON_SOURCE" "$RESOURCES_DIR/AppIcon.icns"
fi
if [[ -d "$ICON_BUNDLE_SOURCE" ]]; then
  ditto "$ICON_BUNDLE_SOURCE" "$RESOURCES_DIR/AppIcon.icon"
fi

swiftc \
  -O \
  -framework AppKit \
  -framework WebKit \
  "$ROOT_DIR/Sources/Mermy/main.swift" \
  -o "$MACOS_DIR/Mermy"

chmod +x "$MACOS_DIR/Mermy"

/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
  -f "$APP_DIR" >/dev/null 2>&1 || true

echo "$APP_DIR"
