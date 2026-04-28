# Mermy

Mermy is a SwiftUI macOS app plus local MCP server for opening Mermaid diagrams from Codex.

## Build

```sh
xcodegen generate
open Mermy.xcodeproj
```

The YAML project definition is in `project.yml`. Generate the Xcode project with XcodeGen, then build and run the `Mermy` app target in Xcode. The app targets macOS 26.0 and should be built with the macOS 26 SDK.

For a command-line build, use Xcode directly:

```sh
xcodebuild -project Mermy.xcodeproj -scheme Mermy -configuration Release build
xcodebuild -project Mermy.xcodeproj -scheme MermyMCP -configuration Release build
```

The app uses the SwiftUI lifecycle and SwiftUI window content. WebKit is bridged through `NSViewRepresentable` for Mermaid rendering, while editor and viewer controls stay native SwiftUI controls.
Launching the app normally opens an editable diagram window. Use the sidebar button to toggle the editor. Edits are validated with Mermaid automatically; valid input repaints the diagram, invalid input leaves the last valid render visible.

The app icon lives in `Resources/AppIcon.icon`, the macOS 26 Icon Composer bundle format. It is checked in and compiled by Xcode with the app target; there are no custom icon generation scripts.

## MCP Tool

The MCP server exposes `show_mermaid`:

```json
{
  "definition": "flowchart LR\n  A --> B",
  "title": "Example"
}
```

Each call opens a new Mermy window. Two-finger scrolling pans the canvas. Trackpad pinch zooms around the pointer, and the SVG is repainted at the active zoom level so text and lines stay sharp.

Codex should point at `bin/mermy-mcp`. The wrapper gives Codex a stable executable path and uses `xcodegen`/`xcodebuild` directly when the Xcode products are missing or stale.
