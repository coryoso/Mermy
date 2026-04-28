import AppKit
import Foundation
import SwiftUI
import WebKit

private let fallbackDiagram = """
flowchart LR
    Codex[Codex MCP Tool] --> Mermy[Mermy SwiftUI App]
    Mermy --> Window[New Mermaid Window]
    Window --> Pan[Two-finger pan]
    Window --> Zoom[Pinch zoom]
"""

@main
struct MermyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Diagram") {
                    appDelegate.openNewDiagram()
                }
                .keyboardShortcut("n", modifiers: [.command])
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var windows: [String: NSWindow] = [:]
    private var handledInitialRequest = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        if let request = requestFromArguments(CommandLine.arguments) {
            handledInitialRequest = true
            openDiagram(request)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, !self.handledInitialRequest, self.windows.isEmpty else { return }
            self.openNewDiagram()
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

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openNewDiagram()
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        guard let identifier = (notification.object as? NSWindow)?.identifier?.rawValue else { return }
        windows.removeValue(forKey: identifier)
    }

    func openNewDiagram() {
        openDiagram(.init(title: "Mermy", definition: fallbackDiagram, startsInEditMode: true))
    }

    private func openDiagram(_ request: DiagramRequest) {
        let identifier = UUID().uuidString
        let rootView = DiagramWindowView(request: request)
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hostingController)

        window.identifier = NSUserInterfaceItemIdentifier(identifier)
        window.title = request.title
        window.setContentSize(NSSize(width: 1120, height: 780))
        window.minSize = NSSize(width: 520, height: 360)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        windows[identifier] = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct DiagramRequest {
    let title: String
    let definition: String
    let startsInEditMode: Bool

    init(title: String, definition: String, startsInEditMode: Bool = false) {
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Mermaid Diagram" : title
        self.definition = definition
        self.startsInEditMode = startsInEditMode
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

private struct DiagramWindowView: View {
    @State private var draftDefinition: String
    @State private var isEditMode: Bool
    @State private var viewerCommand: ViewerCommandRequest?
    @State private var zoomPercent = 100
    @State private var renderStatus: RenderStatus = .checking
    @Environment(\.undoManager) private var undoManager

    init(request: DiagramRequest) {
        _draftDefinition = State(initialValue: request.definition)
        _isEditMode = State(initialValue: request.startsInEditMode)
    }

    var body: some View {
        VStack(spacing: 0) {
            controlBar
            Divider()

            HSplitView {
                if isEditMode {
                    editorPane
                        .frame(minWidth: 300, idealWidth: 420, maxWidth: 620)
                }

                viewerPane
                    .frame(minWidth: 420, minHeight: 320)
                    .layoutPriority(1)
            }
        }
        .frame(minWidth: 640, minHeight: 420)
        .onChange(of: draftDefinition) { _, _ in
            renderStatus = .checking
        }
    }

    private var controlBar: some View {
        HStack(spacing: 10) {
            Button {
                isEditMode.toggle()
            } label: {
                Label("Edit", systemImage: "sidebar.left")
            }
            .labelStyle(.iconOnly)
            .help(isEditMode ? "Hide editor" : "Show editor")

            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var editorPane: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Editor")
                    .font(.headline)

                if case .invalid = renderStatus {
                    Text("Invalid Mermaid")
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if renderStatus == .checking {
                    Text("Checking")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text("\(draftDefinition.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                Button {
                    undoManager?.undo()
                } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                }
                .labelStyle(.iconOnly)
                .help("Undo")
                .disabled(!(undoManager?.canUndo ?? false))

                Button {
                    undoManager?.redo()
                } label: {
                    Label("Redo", systemImage: "arrow.uturn.forward")
                }
                .labelStyle(.iconOnly)
                .help("Redo")
                .disabled(!(undoManager?.canRedo ?? false))
            }
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            TextEditor(text: $draftDefinition)
                .font(.system(.body, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var viewerPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Spacer()

                Button {
                    sendViewerCommand(.fit)
                } label: {
                    Label("Fit", systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .labelStyle(.iconOnly)
                .help("Fit")

                Button {
                    sendViewerCommand(.actualSize)
                } label: {
                    Text("1:1")
                        .font(.caption.monospacedDigit())
                        .frame(minWidth: 24)
                }
                .help("Actual size")

                Divider()
                    .frame(height: 18)

                Button {
                    sendViewerCommand(.zoomOut)
                } label: {
                    Label("Zoom Out", systemImage: "minus.magnifyingglass")
                }
                .labelStyle(.iconOnly)
                .help("Zoom out")

                Text("\(zoomPercent)%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 54)

                Button {
                    sendViewerCommand(.zoomIn)
                } label: {
                    Label("Zoom In", systemImage: "plus.magnifyingglass")
                }
                .labelStyle(.iconOnly)
                .help("Zoom in")
            }
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.bar)

            Divider()

            MermaidWebView(
                definition: draftDefinition,
                command: viewerCommand,
                zoomPercent: $zoomPercent,
                renderStatus: $renderStatus
            )
        }
    }

    private func sendViewerCommand(_ command: ViewerCommand) {
        viewerCommand = ViewerCommandRequest(command: command)
    }
}

private enum RenderStatus: Equatable {
    case checking
    case valid
    case invalid(String)
}

private enum ViewerCommand: String {
    case fit
    case actualSize
    case zoomIn
    case zoomOut
}

private struct ViewerCommandRequest: Equatable {
    let id = UUID()
    let command: ViewerCommand
}

private struct MermaidWebView: NSViewRepresentable {
    let definition: String
    let command: ViewerCommandRequest?
    @Binding var zoomPercent: Int
    @Binding var renderStatus: RenderStatus

    func makeCoordinator() -> Coordinator {
        Coordinator(zoomPercent: $zoomPercent, renderStatus: $renderStatus)
    }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.userContentController.add(context.coordinator, name: "mermy")

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsMagnification = false
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.zoomPercent = $zoomPercent
        context.coordinator.renderStatus = $renderStatus

        if !context.coordinator.loadedDocument {
            context.coordinator.loadedDocument = true
            context.coordinator.lastSentDefinition = definition
            webView.loadHTMLString(htmlDocument(definition: definition), baseURL: Bundle.main.resourceURL)
        } else {
            context.coordinator.sendDefinition(definition)
        }

        guard let command, context.coordinator.handledCommandID != command.id else { return }
        context.coordinator.handledCommandID = command.id
        context.coordinator.sendCommand(command.command)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        var loadedDocument = false
        var scriptReady = false
        var lastSentDefinition: String?
        var pendingDefinition: String?
        var pendingCommand: ViewerCommand?
        var handledCommandID: UUID?
        var zoomPercent: Binding<Int>
        var renderStatus: Binding<RenderStatus>

        init(zoomPercent: Binding<Int>, renderStatus: Binding<RenderStatus>) {
            self.zoomPercent = zoomPercent
            self.renderStatus = renderStatus
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            scriptReady = true
            flushDefinition()
            flushCommand()
        }

        func sendDefinition(_ definition: String) {
            guard definition != lastSentDefinition else { return }
            pendingDefinition = definition
            flushDefinition()
        }

        func sendCommand(_ command: ViewerCommand) {
            pendingCommand = command
            flushCommand()
        }

        private func flushDefinition() {
            guard scriptReady, let webView, let definition = pendingDefinition else { return }
            pendingDefinition = nil
            lastSentDefinition = definition
            webView.evaluateJavaScript("window.mermyViewer?.updateDefinition(\(jsonString(definition)))")
        }

        private func flushCommand() {
            guard scriptReady, let webView, let command = pendingCommand else { return }
            pendingCommand = nil
            webView.evaluateJavaScript("window.mermyViewer?.\(command.rawValue)?.()")
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard
                message.name == "mermy",
                let body = message.body as? [String: Any],
                let type = body["type"] as? String
            else {
                return
            }

            switch type {
            case "zoom":
                let percent: Int?
                if let value = body["percent"] as? Int {
                    percent = value
                } else if let value = body["percent"] as? NSNumber {
                    percent = value.intValue
                } else {
                    percent = nil
                }

                guard let percent else { return }

                DispatchQueue.main.async {
                    self.zoomPercent.wrappedValue = percent
                }

            case "render":
                let isValid = body["valid"] as? Bool ?? false
                let message = body["message"] as? String ?? "Invalid Mermaid"

                DispatchQueue.main.async {
                    self.renderStatus.wrappedValue = isValid ? .valid : .invalid(message)
                }

            default:
                return
            }
        }
    }
}

private func htmlDocument(definition: String) -> String {
    let definitionJSON = jsonString(definition)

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
          --dot: rgba(58, 73, 91, 0.18);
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
            --dot: rgba(220, 232, 240, 0.14);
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
          background-image: radial-gradient(circle, var(--dot) 1px, transparent 1.25px);
          background-position: 0 0;
          background-size: 24px 24px;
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
          min-width: 0;
          min-height: 0;
          padding: 0;
          border: 0;
          background: transparent;
          box-shadow: none;
        }

        #diagram svg {
          display: block;
          max-width: none;
          overflow: visible;
          shape-rendering: geometricPrecision;
          text-rendering: geometricPrecision;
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
      <script src="mermaid.min.js"></script>
      <script>
        const initialDefinition = \(definitionJSON);
        const surface = document.getElementById('surface');
        const content = document.getElementById('content');
        const diagram = document.getElementById('diagram');
        const minScale = 0.05;
        const maxScale = 8;

        let scale = 1;
        let x = 0;
        let y = 0;
        let dragging = false;
        let lastPointer = null;
        let gestureStartScale = 1;
        let basePadding = 0;
        let baseBorder = 0;
        let lastPublishedZoomPercent = null;
        let acceptedDefinition = null;
        let renderGeneration = 0;

        let viewState = {
          baseSVGSize: null,
          baseDiagramSize: null
        };

        function clamp(value, min, max) {
          return Math.max(min, Math.min(max, value));
        }

        function publishZoom() {
          const percent = Math.round(scale * 100);
          if (percent === lastPublishedZoomPercent) {
            return;
          }
          lastPublishedZoomPercent = percent;
          window.webkit?.messageHandlers?.mermy?.postMessage({ type: 'zoom', percent });
        }

        function publishRenderStatus(valid, message = '') {
          window.webkit?.messageHandlers?.mermy?.postMessage({ type: 'render', valid, message });
        }

        function applyTransform() {
          content.style.transform = `translate(${x}px, ${y}px)`;
          publishZoom();
        }

        function readSVGSize(svg) {
          const viewBox = svg.viewBox && svg.viewBox.baseVal;
          if (viewBox && viewBox.width > 0 && viewBox.height > 0) {
            return { width: viewBox.width, height: viewBox.height };
          }

          const width = parseFloat(svg.getAttribute('width'));
          const height = parseFloat(svg.getAttribute('height'));
          if (Number.isFinite(width) && Number.isFinite(height) && width > 0 && height > 0) {
            return { width, height };
          }

          const bounds = svg.getBBox();
          return {
            width: Math.max(1, bounds.width),
            height: Math.max(1, bounds.height)
          };
        }

        function redrawForScale() {
          const svg = diagram.querySelector('svg');
          if (!svg) {
            return;
          }

          if (!viewState.baseSVGSize) {
            viewState.baseSVGSize = readSVGSize(svg);
          }

          const width = Math.max(1, viewState.baseSVGSize.width * scale);
          const height = Math.max(1, viewState.baseSVGSize.height * scale);
          svg.setAttribute('width', `${width}`);
          svg.setAttribute('height', `${height}`);
          svg.style.width = `${width}px`;
          svg.style.height = `${height}px`;
          svg.style.maxWidth = 'none';
        }

        function rememberBaseDiagramSize() {
          if (viewState.baseSVGSize) {
            viewState.baseDiagramSize = {
              width: viewState.baseSVGSize.width + basePadding * 2 + baseBorder,
              height: viewState.baseSVGSize.height + basePadding * 2 + baseBorder
            };
            return;
          }

          const bounds = diagram.getBoundingClientRect();
          if (bounds.width > 0 && bounds.height > 0) {
            viewState.baseDiagramSize = {
              width: bounds.width / scale,
              height: bounds.height / scale
            };
          }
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
          redrawForScale();
          applyTransform();
        }

        function zoomBy(multiplier) {
          const rect = surface.getBoundingClientRect();
          zoomAt(scale * multiplier, rect.left + rect.width / 2, rect.top + rect.height / 2);
        }

        function fitToView() {
          const rect = surface.getBoundingClientRect();
          rememberBaseDiagramSize();
          if (!viewState.baseDiagramSize) {
            return;
          }

          const padding = 96;
          const next = clamp(
            Math.min(
              (rect.width - padding) / viewState.baseDiagramSize.width,
              (rect.height - padding) / viewState.baseDiagramSize.height
            ),
            minScale,
            2
          );
          scale = next;
          x = (rect.width - viewState.baseDiagramSize.width * scale) / 2;
          y = (rect.height - viewState.baseDiagramSize.height * scale) / 2;
          redrawForScale();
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

        window.addEventListener('resize', fitToView);

        window.mermyViewer = {
          fit: fitToView,
          actualSize() {
            const rect = surface.getBoundingClientRect();
            zoomAt(1, rect.left + rect.width / 2, rect.top + rect.height / 2);
          },
          zoomIn() {
            zoomBy(1.2);
          },
          zoomOut() {
            zoomBy(1 / 1.2);
          },
          updateDefinition(nextDefinition) {
            renderCandidate(nextDefinition, { fitAfterRender: true });
          }
        };

        mermaid.initialize({
          startOnLoad: false,
          securityLevel: 'loose',
          theme: matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'default'
        });

        function resetDiagramMetrics() {
          viewState.baseSVGSize = null;
          viewState.baseDiagramSize = null;
        }

        function showError(error) {
          diagram.innerHTML = `<div id="error">${String(error && error.message ? error.message : error)}</div>`;
          resetDiagramMetrics();
          scale = 1;
          redrawForScale();
          rememberBaseDiagramSize();
          requestAnimationFrame(fitToView);
        }

        async function renderCandidate(nextDefinition, options = {}) {
          const generation = ++renderGeneration;
          const trimmedDefinition = nextDefinition.trim();

          if (!trimmedDefinition) {
            publishRenderStatus(false, 'Diagram is empty.');
            return;
          }

          try {
            const result = await mermaid.render(`mermy-${Date.now()}-${generation}`, nextDefinition);
            if (generation !== renderGeneration) {
              return;
            }

            acceptedDefinition = nextDefinition;
            diagram.innerHTML = result.svg;
            resetDiagramMetrics();
            redrawForScale();
            rememberBaseDiagramSize();
            if (result.bindFunctions) {
              result.bindFunctions(diagram);
            }
            publishRenderStatus(true);

            if (options.fitAfterRender) {
              requestAnimationFrame(fitToView);
            } else {
              requestAnimationFrame(() => {
                redrawForScale();
                applyTransform();
              });
            }
          } catch (error) {
            if (generation !== renderGeneration) {
              return;
            }

            publishRenderStatus(false, String(error && error.message ? error.message : error));
            if (!acceptedDefinition) {
              showError(error);
            }
          }
        }

        renderCandidate(initialDefinition, { fitAfterRender: true });
      </script>
    </body>
    </html>
    """
}

private func jsonString(_ value: String) -> String {
    let data = try! JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
    return String(data: data, encoding: .utf8)!
}
