#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESOURCES_DIR="$ROOT_DIR/Resources"
WORK_DIR="$ROOT_DIR/build/icon-sources"
ICON_BUNDLE="$RESOURCES_DIR/AppIcon.icon"
PREVIEW_PNG="$RESOURCES_DIR/AppIcon.png"
ICONSET_DIR="$RESOURCES_DIR/AppIcon.iconset"
ICNS_PATH="$RESOURCES_DIR/AppIcon.icns"
GLYPH_PNG="$WORK_DIR/AppIconGlyph.png"
NODES_PNG="$WORK_DIR/AppIconNodes.png"
SWIFT_PREVIEW_PNG="$WORK_DIR/AppIconPreview.png"
ICON_COMPOSER_ICTOOL="/Applications/Xcode-26.4.1.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool"

mkdir -p "$RESOURCES_DIR"
mkdir -p "$WORK_DIR"
rm -rf "$ICON_BUNDLE" "$ICONSET_DIR"
swift "$ROOT_DIR/scripts/render-icon-sources.swift" "$WORK_DIR"

mkdir -p "$ICON_BUNDLE/Assets"
cp "$GLYPH_PNG" "$ICON_BUNDLE/Assets/foreground.png"
cp "$NODES_PNG" "$ICON_BUNDLE/Assets/Nodes.png"
cat >"$ICON_BUNDLE/icon.json" <<'JSON'
{
  "groups": [
    {
      "layers": [
        {
          "image-name": "foreground.png",
          "name": "glyph",
          "glass": true,
          "position": {
            "scale": 0.56,
            "translation-in-points": [0, 0]
          }
        },
        {
          "image-name": "Nodes.png",
          "name": "Nodes",
          "opacity": 0.84,
          "blend-mode": "normal",
          "glass": true,
          "position": {
            "scale": 0.56,
            "translation-in-points": [0, 0]
          }
        }
      ],
      "name": "Foreground",
      "specular": true,
      "shadow": {
        "kind": "layer-color",
        "opacity": 0.48
      },
      "blur-material": 0.28,
      "translucency": {
        "enabled": true,
        "value": 0.36
      }
    }
  ],
  "supported-platforms": {
    "squares": "shared",
    "circles": ["watchOS"]
  },
  "fill-specializations": [
    {
      "value": {
        "solid": "srgb:0.05882,0.41961,0.45098,1.00000"
      }
    },
    {
      "appearance": "dark",
      "value": {
        "solid": "srgb:0.07451,0.14510,0.16863,1.00000"
      }
    }
  ]
}
JSON

if [[ -x "$ICON_COMPOSER_ICTOOL" ]]; then
  "$ICON_COMPOSER_ICTOOL" "$ICON_BUNDLE" \
    --export-image \
    --output-file "$PREVIEW_PNG" \
    --platform macOS \
    --rendition Default \
    --width 1024 \
    --height 1024 \
    --scale 1 >/dev/null
else
  cp "$SWIFT_PREVIEW_PNG" "$PREVIEW_PNG"
fi

mkdir -p "$ICONSET_DIR"
sips -z 16 16 "$PREVIEW_PNG" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
sips -z 32 32 "$PREVIEW_PNG" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$PREVIEW_PNG" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
sips -z 64 64 "$PREVIEW_PNG" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$PREVIEW_PNG" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
sips -z 256 256 "$PREVIEW_PNG" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$PREVIEW_PNG" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
sips -z 512 512 "$PREVIEW_PNG" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$PREVIEW_PNG" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
sips -z 1024 1024 "$PREVIEW_PNG" --out "$ICONSET_DIR/icon_512x512@2x.png" >/dev/null

iconutil -c icns "$ICONSET_DIR" -o "$ICNS_PATH"
rm -rf "$ICONSET_DIR"

echo "$ICON_BUNDLE"
echo "$ICNS_PATH"
