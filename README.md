# Mermy

Mermy is a small macOS app plus local MCP server for opening Mermaid diagrams from Codex.

## Build

```sh
scripts/build-all.sh
```

The YAML project definition is in `project.yml`. The build scripts create `build/Mermy.app` and `build/mermy-mcp` directly with the Xcode toolchain.

The app icon lives in `Resources/AppIcon.icon`, the macOS 26 Icon Composer bundle format. `Resources/AppIcon.icns` is generated from the same artwork as a fallback for the direct command-line app build.

## MCP Tool

The MCP server exposes `show_mermaid`:

```json
{
  "definition": "flowchart LR\n  A --> B",
  "title": "Example"
}
```

Each call opens a new Mermy window. Two-finger scrolling pans the canvas. Trackpad pinch zooms around the pointer.

Codex should point at `bin/mermy-mcp`, which builds and runs the native Swift MCP executable.
