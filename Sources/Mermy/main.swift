import AppKit
import Foundation
import WebKit

private let fallbackDiagram = """
flowchart LR
    Codex[Codex MCP Tool] --> Mermy[Mermy macOS App]
    Mermy --> Window[New Mermaid Window]
    Window --> Pan[Two-finger pan]
    Window --> Zoom[Pinch zoom]
"""

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windows: [DiagramWindowController] = []
    private var handledInitialRequest = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let request = requestFromArguments(CommandLine.arguments) {
            handledInitialRequest = true
            openDiagram(request)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, !self.handledInitialRequest, self.windows.isEmpty else { return }
            self.openDiagram(.init(title: "Mermy", definition: fallbackDiagram))
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            guard let request = DiagramRequest(url: url) else { continue }
            handledInitialRequest = true
            openDiagram(request)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    private func openDiagram(_ request: DiagramRequest) {
        let controller = DiagramWindowController(title: request.title, definition: request.definition) { [weak self] controller in
            self?.windows.removeAll { $0 === controller }
        }
        windows.append(controller)
        controller.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private var appDelegate: AppDelegate?

MainActor.assumeIsolated {
    let application = NSApplication.shared
    let delegate = AppDelegate()
    appDelegate = delegate

    application.delegate = delegate
    application.setActivationPolicy(.regular)
    application.run()
}

private struct DiagramRequest {
    let title: String
    let definition: String

    init(title: String, definition: String) {
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Mermaid Diagram" : title
        self.definition = definition
    }

    init?(url: URL) {
        guard url.scheme == "mermy" else { return nil }

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []
        let title = queryItems.first(named: "title")?.value ?? "Mermaid Diagram"

        if let filePath = queryItems.first(named: "file")?.value {
            let fileURL = URL(fileURLWithPath: filePath)
            guard let definition = try? String(contentsOf: fileURL, encoding: .utf8) else { return nil }
            self.init(title: title, definition: definition)
            return
        }

        if let encodedDefinition = queryItems.first(named: "definition")?.value,
           let data = Data(base64Encoded: encodedDefinition),
           let definition = String(data: data, encoding: .utf8) {
            self.init(title: title, definition: definition)
            return
        }

        return nil
    }
}

private extension Array where Element == URLQueryItem {
    func first(named name: String) -> URLQueryItem? {
        first { $0.name == name }
    }
}

private func requestFromArguments(_ arguments: [String]) -> DiagramRequest? {
    var title = "Mermaid Diagram"
    var filePath: String?
    var inlineDefinition: String?

    var index = 1
    while index < arguments.count {
        switch arguments[index] {
        case "--title" where index + 1 < arguments.count:
            title = arguments[index + 1]
            index += 2
        case "--file" where index + 1 < arguments.count:
            filePath = arguments[index + 1]
            index += 2
        case "--definition" where index + 1 < arguments.count:
            inlineDefinition = arguments[index + 1]
            index += 2
        default:
            index += 1
        }
    }

    if let filePath,
       let definition = try? String(contentsOf: URL(fileURLWithPath: filePath), encoding: .utf8) {
        return DiagramRequest(title: title, definition: definition)
    }

    if let inlineDefinition {
        return DiagramRequest(title: title, definition: inlineDefinition)
    }

    return nil
}

final class DiagramWindowController: NSWindowController, NSWindowDelegate {
    private let onClose: (DiagramWindowController) -> Void

    init(title: String, definition: String, onClose: @escaping (DiagramWindowController) -> Void) {
        self.onClose = onClose

        let contentController = DiagramViewController(title: title, definition: definition)
        let window = NSWindow(contentViewController: contentController)
        window.title = title
        window.setContentSize(NSSize(width: 1120, height: 780))
        window.minSize = NSSize(width: 520, height: 360)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) {
        nil
    }

    func windowWillClose(_ notification: Notification) {
        onClose(self)
    }
}

final class DiagramViewController: NSViewController, WKNavigationDelegate {
    private let diagramTitle: String
    private let definition: String
    private var webView: WKWebView!

    init(title: String, definition: String) {
        self.diagramTitle = title
        self.definition = definition
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func loadView() {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true

        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.allowsMagnification = false
        view = webView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        webView.loadHTMLString(htmlDocument(), baseURL: Bundle.main.resourceURL)
    }

    private func htmlDocument() -> String {
        let titleJSON = Self.jsonString(diagramTitle)
        let definitionJSON = Self.jsonString(definition)

        return """
        <!doctype html>
        <html>
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <style>
            :root {
              color-scheme: light dark;
              --background: #f6f7f9;
              --surface: #ffffff;
              --text: #171a1f;
              --muted: #5f6978;
              --line: #d8dde6;
              --accent: #116d6e;
              --shadow: rgba(14, 21, 31, 0.16);
            }

            @media (prefers-color-scheme: dark) {
              :root {
                --background: #17191d;
                --surface: #22262d;
                --text: #eef1f4;
                --muted: #a7b0bd;
                --line: #3b414b;
                --accent: #42b7b1;
                --shadow: rgba(0, 0, 0, 0.34);
              }
            }

            html,
            body {
              width: 100%;
              height: 100%;
              margin: 0;
              overflow: hidden;
              background: var(--background);
              color: var(--text);
              font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", Helvetica, Arial, sans-serif;
            }

            #surface {
              position: fixed;
              inset: 0;
              overflow: hidden;
              background-color: var(--background);
              background-image:
                linear-gradient(var(--line) 1px, transparent 1px),
                linear-gradient(90deg, var(--line) 1px, transparent 1px);
              background-size: 32px 32px;
              cursor: grab;
              user-select: none;
              touch-action: none;
            }

            #surface:active {
              cursor: grabbing;
            }

            #content {
              position: absolute;
              top: 0;
              left: 0;
              transform-origin: 0 0;
              will-change: transform;
            }

            #diagram {
              display: inline-block;
              min-width: 320px;
              min-height: 200px;
              padding: 32px;
              border: 1px solid var(--line);
              border-radius: 8px;
              background: var(--surface);
              box-shadow: 0 18px 42px var(--shadow);
            }

            #diagram svg {
              display: block;
              max-width: none;
              height: auto;
            }

            #toolbar {
              position: fixed;
              top: 14px;
              left: 14px;
              z-index: 10;
              display: flex;
              align-items: center;
              gap: 8px;
              max-width: calc(100vw - 28px);
              padding: 7px;
              border: 1px solid var(--line);
              border-radius: 8px;
              background: color-mix(in srgb, var(--surface) 86%, transparent);
              box-shadow: 0 12px 28px var(--shadow);
              backdrop-filter: blur(18px);
            }

            #title {
              max-width: min(44vw, 520px);
              overflow: hidden;
              text-overflow: ellipsis;
              white-space: nowrap;
              padding: 0 8px 0 4px;
              color: var(--muted);
              font-size: 13px;
              line-height: 28px;
            }

            button {
              width: 34px;
              height: 28px;
              padding: 0;
              border: 1px solid var(--line);
              border-radius: 6px;
              background: var(--surface);
              color: var(--text);
              font: 600 13px/1 -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif;
            }

            button:hover {
              border-color: var(--accent);
            }

            #zoomLabel {
              width: 54px;
              color: var(--muted);
              font-size: 12px;
              line-height: 28px;
              text-align: center;
              font-variant-numeric: tabular-nums;
            }

            #error {
              max-width: 760px;
              white-space: pre-wrap;
              color: #b42318;
              font: 13px/1.45 ui-monospace, "SF Mono", Menlo, Consolas, monospace;
            }
          </style>
        </head>
        <body>
          <div id="surface">
            <div id="content">
              <div id="diagram"></div>
            </div>
          </div>
          <div id="toolbar">
            <div id="title"></div>
            <button id="fit" title="Fit">Fit</button>
            <button id="actual" title="Actual size">1:1</button>
            <button id="zoomOut" title="Zoom out">-</button>
            <div id="zoomLabel">100%</div>
            <button id="zoomIn" title="Zoom in">+</button>
          </div>
          <script src="mermaid.min.js"></script>
          <script>
            const diagramTitle = \(titleJSON);
            const definition = \(definitionJSON);
            const surface = document.getElementById('surface');
            const content = document.getElementById('content');
            const diagram = document.getElementById('diagram');
            const title = document.getElementById('title');
            const zoomLabel = document.getElementById('zoomLabel');
            const minScale = 0.05;
            const maxScale = 8;

            let scale = 1;
            let x = 0;
            let y = 0;
            let dragging = false;
            let lastPointer = null;
            let gestureStartScale = 1;

            title.textContent = diagramTitle;

            function clamp(value, min, max) {
              return Math.max(min, Math.min(max, value));
            }

            function applyTransform() {
              content.style.transform = `translate(${x}px, ${y}px) scale(${scale})`;
              zoomLabel.textContent = `${Math.round(scale * 100)}%`;
            }

            function zoomAt(nextScale, clientX, clientY) {
              const rect = surface.getBoundingClientRect();
              const next = clamp(nextScale, minScale, maxScale);
              const px = clientX - rect.left;
              const py = clientY - rect.top;
              const wx = (px - x) / scale;
              const wy = (py - y) / scale;
              scale = next;
              x = px - wx * scale;
              y = py - wy * scale;
              applyTransform();
            }

            function zoomBy(multiplier) {
              const rect = surface.getBoundingClientRect();
              zoomAt(scale * multiplier, rect.left + rect.width / 2, rect.top + rect.height / 2);
            }

            function fitToView() {
              const rect = surface.getBoundingClientRect();
              const bounds = diagram.getBoundingClientRect();
              const rawWidth = bounds.width / scale;
              const rawHeight = bounds.height / scale;
              if (!rawWidth || !rawHeight) {
                return;
              }

              const padding = 96;
              const next = clamp(Math.min((rect.width - padding) / rawWidth, (rect.height - padding) / rawHeight), minScale, 2);
              scale = next;
              x = (rect.width - rawWidth * scale) / 2;
              y = (rect.height - rawHeight * scale) / 2;
              applyTransform();
            }

            surface.addEventListener('wheel', (event) => {
              event.preventDefault();
              if (event.ctrlKey || Math.abs(event.deltaZ) > 0) {
                zoomAt(scale * Math.exp(-event.deltaY * 0.01), event.clientX, event.clientY);
              } else {
                x -= event.deltaX;
                y -= event.deltaY;
                applyTransform();
              }
            }, { passive: false });

            surface.addEventListener('gesturestart', (event) => {
              event.preventDefault();
              gestureStartScale = scale;
            }, { passive: false });

            surface.addEventListener('gesturechange', (event) => {
              event.preventDefault();
              zoomAt(gestureStartScale * event.scale, event.clientX, event.clientY);
            }, { passive: false });

            surface.addEventListener('pointerdown', (event) => {
              if (event.button !== 0) {
                return;
              }
              dragging = true;
              lastPointer = { x: event.clientX, y: event.clientY };
              surface.setPointerCapture(event.pointerId);
            });

            surface.addEventListener('pointermove', (event) => {
              if (!dragging || !lastPointer) {
                return;
              }
              x += event.clientX - lastPointer.x;
              y += event.clientY - lastPointer.y;
              lastPointer = { x: event.clientX, y: event.clientY };
              applyTransform();
            });

            surface.addEventListener('pointerup', (event) => {
              dragging = false;
              lastPointer = null;
              surface.releasePointerCapture(event.pointerId);
            });

            surface.addEventListener('pointercancel', () => {
              dragging = false;
              lastPointer = null;
            });

            document.getElementById('fit').addEventListener('click', fitToView);
            document.getElementById('actual').addEventListener('click', () => {
              const rect = surface.getBoundingClientRect();
              zoomAt(1, rect.left + rect.width / 2, rect.top + rect.height / 2);
            });
            document.getElementById('zoomIn').addEventListener('click', () => zoomBy(1.2));
            document.getElementById('zoomOut').addEventListener('click', () => zoomBy(1 / 1.2));
            window.addEventListener('resize', fitToView);

            async function render() {
              try {
                mermaid.initialize({
                  startOnLoad: false,
                  securityLevel: 'loose',
                  theme: matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'default'
                });
                const result = await mermaid.render(`mermy-${Date.now()}`, definition);
                diagram.innerHTML = result.svg;
                if (result.bindFunctions) {
                  result.bindFunctions(diagram);
                }
                requestAnimationFrame(fitToView);
              } catch (error) {
                diagram.innerHTML = `<div id="error">${String(error && error.message ? error.message : error)}</div>`;
                requestAnimationFrame(fitToView);
              }
            }

            render();
          </script>
        </body>
        </html>
        """
    }

    private static func jsonString(_ value: String) -> String {
        let data = try! JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
        return String(data: data, encoding: .utf8)!
    }
}
