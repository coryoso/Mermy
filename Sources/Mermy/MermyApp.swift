import AppKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers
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

                Button("Open MMD...") {
                    appDelegate.openMMDFromPanel()
                }
                .keyboardShortcut("o", modifiers: [.command])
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
        openDiagramURLs(urls)
    }

    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        openDiagramURLs([URL(fileURLWithPath: filename)])
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let opened = openDiagramURLs(filenames.map { URL(fileURLWithPath: $0) })
        sender.reply(toOpenOrPrint: opened ? .success : .failure)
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

    func openMMDFromPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open MMD"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.mermaidDiagram]

        panel.begin { [weak self] response in
            guard response == .OK else { return }
            let urls = panel.urls
            Task { @MainActor in
                self?.openDiagramURLs(urls)
            }
        }
    }

    @discardableResult
    private func openDiagramURLs(_ urls: [URL]) -> Bool {
        var openedAnyDiagram = false

        for url in urls {
            guard let request = DiagramRequest(url: url) else { continue }
            handledInitialRequest = true
            openedAnyDiagram = true
            openDiagram(request)
        }

        if !urls.isEmpty, !openedAnyDiagram {
            NSSound.beep()
        }

        return openedAnyDiagram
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
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.isMovableByWindowBackground = true
        window.representedURL = request.sourceURL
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
    let sourceURL: URL?

    init(title: String, definition: String, startsInEditMode: Bool = false, sourceURL: URL? = nil) {
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Mermaid Diagram" : title
        self.definition = definition
        self.startsInEditMode = startsInEditMode
        self.sourceURL = sourceURL
    }

    init?(url: URL) {
        if url.isFileURL {
            self.init(fileURL: url)
            return
        }

        guard url.scheme == "mermy" else { return nil }

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []
        let title = queryItems.first(named: "title")?.value ?? "Mermaid Diagram"

        if let filePath = queryItems.first(named: "file")?.value {
            let fileURL = URL(fileURLWithPath: filePath)
            guard let definition = Self.readDefinition(from: fileURL) else { return nil }
            self.init(title: title, definition: definition, sourceURL: fileURL)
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

    private init?(fileURL: URL) {
        guard fileURL.pathExtension.caseInsensitiveCompare("mmd") == .orderedSame else { return nil }
        guard let definition = Self.readDefinition(from: fileURL) else { return nil }
        self.init(title: fileURL.deletingPathExtension().lastPathComponent, definition: definition, sourceURL: fileURL)
    }

    private static func readDefinition(from fileURL: URL) -> String? {
        let didStartAccessing = fileURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccessing {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }

        return try? String(contentsOf: fileURL, encoding: .utf8)
    }
}

private extension UTType {
    static let mermaidDiagram = UTType(exportedAs: "com.corneliuscarl.mermy.mmd", conformingTo: .plainText)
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
        return DiagramRequest(title: title, definition: definition, sourceURL: URL(fileURLWithPath: filePath))
    }

    if let inlineDefinition {
        return DiagramRequest(title: title, definition: inlineDefinition)
    }

    return nil
}

private struct DiagramWindowView: View {
    private let documentTitle: String

    @State private var draftDefinition: String
    @State private var isEditMode: Bool
    @State private var viewerCommand: ViewerCommandRequest?
    @State private var zoomPercent = 100
    @State private var renderStatus: RenderStatus = .checking

    init(request: DiagramRequest) {
        documentTitle = request.title
        _draftDefinition = State(initialValue: request.definition)
        _isEditMode = State(initialValue: request.startsInEditMode)
    }

    var body: some View {
        HStack(spacing: 0) {
            if isEditMode {
                editorPane
                    .frame(width: 320)
                    .transition(.move(edge: .leading).combined(with: .opacity))

                Divider()
            }

            viewerPane
                .frame(minWidth: 420, minHeight: 320)
                .layoutPriority(1)
        }
        .frame(minWidth: 640, minHeight: 420)
        .tint(Color(red: 0.42, green: 0.23, blue: 0.78))
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    withAnimation(.smooth(duration: 0.22)) {
                        isEditMode.toggle()
                    }
                } label: {
                    Label(isEditMode ? "Hide Editor" : "Open Editor", systemImage: "sidebar.left")
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .help(isEditMode ? "Hide editor" : "Show editor")
            }
        }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .animation(.smooth(duration: 0.22), value: isEditMode)
        .onChange(of: draftDefinition) { _, _ in
            renderStatus = .checking
        }
    }

    private var editorPane: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Editor")
                    .font(.headline)

                if case .invalid(let message) = renderStatus {
                    Label("Invalid", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Color(red: 0.65, green: 0.22, blue: 0.72))
                        .help(message)
                }

                Spacer()

                Button {
                    draftDefinition = MermaidFormatter.format(draftDefinition)
                    renderStatus = .checking
                } label: {
                    Label("Format", systemImage: "text.alignleft")
                }
                .labelStyle(.iconOnly)
                .help("Format diagram")
            }
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            MermaidCodeEditor(text: $draftDefinition)
        }
        .background {
            ZStack {
                Color(red: 0.52, green: 0.38, blue: 0.88).opacity(0.1)
                Rectangle().fill(.thinMaterial)
            }
        }
    }

    private var viewerPane: some View {
        ZStack(alignment: .bottomTrailing) {
            MermaidWebView(
                definition: draftDefinition,
                command: viewerCommand,
                zoomPercent: $zoomPercent,
                renderStatus: $renderStatus
            )
            .ignoresSafeArea(.container, edges: .all)

            floatingZoomControls
                .padding(14)
        }
    }

    private func sendViewerCommand(_ command: ViewerCommand) {
        viewerCommand = ViewerCommandRequest(command: command)
    }

    private var floatingZoomControls: some View {
        HStack(spacing: 8) {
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
                .foregroundStyle(Color(red: 0.45, green: 0.38, blue: 0.62))
                .frame(width: 54)

            Button {
                sendViewerCommand(.zoomIn)
            } label: {
                Label("Zoom In", systemImage: "plus.magnifyingglass")
            }
            .labelStyle(.iconOnly)
            .help("Zoom in")
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .glassEffect(in: Capsule())
    }
}

private struct MermaidCodeEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = MermaidEditorTextView()
        textView.string = text
        textView.delegate = context.coordinator
        textView.font = MermaidSyntaxHighlighter.font
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        textView.typingAttributes = MermaidSyntaxHighlighter.baseAttributes

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.applyHighlighting()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }
        context.coordinator.text = $text

        guard textView.string != text else {
            return
        }

        let selectedRange = textView.selectedRange()
        context.coordinator.isApplyingExternalChange = true
        textView.string = text
        textView.setSelectedRange(NSRange(location: min(selectedRange.location, (text as NSString).length), length: 0))
        textView.typingAttributes = MermaidSyntaxHighlighter.baseAttributes
        context.coordinator.isApplyingExternalChange = false
        context.coordinator.applyHighlighting()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        weak var textView: NSTextView?
        var isApplyingExternalChange = false
        private var isRequestingCompletion = false

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalChange, let textView else { return }
            text.wrappedValue = textView.string
            applyHighlighting()
            requestCompletionIfUseful()
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.insertNewline(_:)) else {
                return false
            }

            let insertion = "\n" + MermaidFormatter.indentationForNewLine(after: currentLineBeforeSelection(in: textView))
            textView.insertText(insertion, replacementRange: textView.selectedRange())
            return true
        }

        func textView(
            _ textView: NSTextView,
            completions words: [String],
            forPartialWordRange charRange: NSRange,
            indexOfSelectedItem index: UnsafeMutablePointer<Int>?
        ) -> [String] {
            let prefix = (textView.string as NSString).substring(with: charRange)
            index?.pointee = 0
            return MermaidCompletions.suggestions(matching: prefix)
        }

        func applyHighlighting() {
            guard let textView else { return }
            MermaidSyntaxHighlighter.apply(to: textView)
        }

        private func requestCompletionIfUseful() {
            guard !isRequestingCompletion, let textView else { return }
            guard let event = NSApp.currentEvent, event.type == .keyDown else { return }
            guard
                let character = event.charactersIgnoringModifiers?.unicodeScalars.first,
                MermaidCompletions.triggerCharacters.contains(character)
            else {
                return
            }

            let wordRange = MermaidCompletions.currentWordRange(in: textView)
            let prefix = (textView.string as NSString).substring(with: wordRange)
            guard prefix.count >= 2, !MermaidCompletions.suggestions(matching: prefix).isEmpty else {
                return
            }

            isRequestingCompletion = true
            DispatchQueue.main.async { [weak self, weak textView] in
                textView?.complete(nil)
                self?.isRequestingCompletion = false
            }
        }

        private func currentLineBeforeSelection(in textView: NSTextView) -> String {
            let selectedRange = textView.selectedRange()
            let source = textView.string as NSString
            let location = min(selectedRange.location, source.length)
            let lineRange = source.lineRange(for: NSRange(location: location, length: 0))
            let lineLength = max(0, location - lineRange.location)
            return source.substring(with: NSRange(location: lineRange.location, length: lineLength))
        }
    }
}

private final class MermaidEditorTextView: NSTextView {
    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.control),
           !flags.contains(.command),
           !flags.contains(.option),
           event.keyCode == 49 {
            complete(nil)
            return
        }

        super.keyDown(with: event)
    }
}

@MainActor
private enum MermaidSyntaxHighlighter {
    static let font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)

    static var baseAttributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.defaultTabInterval = 32
        paragraph.lineSpacing = 1.5

        return [
            .font: font,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
            .ligature: 0
        ]
    }

    private static let commentRegex = try! NSRegularExpression(pattern: #"%%.*$"#)
    private static let directiveRegex = try! NSRegularExpression(pattern: #"%%\{.*\}%%"#)
    private static let keywordRegex = try! NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9_])(flowchart|graph|sequenceDiagram|classDiagram|classDiagram-v2|stateDiagram|stateDiagram-v2|erDiagram|gantt|pie|journey|gitGraph|mindmap|timeline|quadrantChart|requirementDiagram|C4Context|C4Container|subgraph|end|participant|actor|activate|deactivate|loop|alt|else|opt|par|and|critical|break|rect|classDef|class|style|linkStyle|click|state|note|Note|over|section|title|accTitle|accDescr|direction)(?![A-Za-z0-9_])"#
    )
    private static let arrowRegex = try! NSRegularExpression(pattern: #"<-->|-->|---|==>|-\.->|--[ox]|->>|-->>|->|=>"#)
    private static let labelRegex = try! NSRegularExpression(pattern: #""[^"]*"|\[[^\]]*\]|\([^\)]*\)|\{[^\}]*\}"#)

    static func apply(to textView: NSTextView) {
        guard let storage = textView.textStorage else { return }

        let source = storage.string
        let fullRange = NSRange(location: 0, length: (source as NSString).length)
        guard fullRange.length > 0 else {
            textView.typingAttributes = baseAttributes
            return
        }

        let selectedRanges = textView.selectedRanges
        storage.beginEditing()
        storage.setAttributes(baseAttributes, range: fullRange)

        apply(labelRegex, to: storage, in: fullRange, attributes: [.foregroundColor: NSColor(srgbRed: 0.58, green: 0.45, blue: 0.86, alpha: 1)])
        apply(keywordRegex, to: storage, in: fullRange, attributes: [.foregroundColor: NSColor(srgbRed: 0.42, green: 0.23, blue: 0.78, alpha: 1), .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)])
        apply(arrowRegex, to: storage, in: fullRange, attributes: [.foregroundColor: NSColor(srgbRed: 0.49, green: 0.35, blue: 0.93, alpha: 1), .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)])
        apply(directiveRegex, to: storage, in: fullRange, attributes: [.foregroundColor: NSColor(srgbRed: 0.72, green: 0.33, blue: 0.82, alpha: 1)])
        apply(commentRegex, to: storage, in: fullRange, attributes: [.foregroundColor: NSColor(srgbRed: 0.48, green: 0.42, blue: 0.58, alpha: 1)])

        storage.endEditing()
        textView.selectedRanges = selectedRanges
        textView.typingAttributes = baseAttributes
    }

    private static func apply(
        _ regex: NSRegularExpression,
        to storage: NSTextStorage,
        in range: NSRange,
        attributes: [NSAttributedString.Key: Any]
    ) {
        let source = storage.string
        regex.enumerateMatches(in: source, range: range) { match, _, _ in
            guard let match else { return }
            storage.addAttributes(attributes, range: match.range)
        }
    }
}

private enum MermaidCompletions {
    static let triggerCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_-"))

    private static let words = [
        "flowchart LR",
        "flowchart TD",
        "graph LR",
        "graph TD",
        "sequenceDiagram",
        "classDiagram",
        "stateDiagram-v2",
        "erDiagram",
        "gantt",
        "pie",
        "journey",
        "gitGraph",
        "mindmap",
        "timeline",
        "quadrantChart",
        "requirementDiagram",
        "C4Context",
        "C4Container",
        "subgraph ",
        "direction LR",
        "direction TD",
        "participant ",
        "actor ",
        "activate ",
        "deactivate ",
        "Note over ",
        "loop ",
        "alt ",
        "else",
        "opt ",
        "par ",
        "and ",
        "critical ",
        "break ",
        "rect ",
        "classDef ",
        "class ",
        "style ",
        "linkStyle ",
        "click ",
        "state ",
        "title ",
        "accTitle: ",
        "accDescr: ",
        "-->",
        "---",
        "-.->",
        "==>",
        "--o",
        "--x"
    ]

    static func suggestions(matching prefix: String) -> [String] {
        let normalizedPrefix = prefix.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedPrefix.isEmpty else {
            return words
        }

        return words
            .filter { word in
                let lowercasedWord = word.lowercased()
                return lowercasedWord.hasPrefix(normalizedPrefix) || lowercasedWord.split(separator: " ").contains { $0.hasPrefix(normalizedPrefix) }
            }
    }

    @MainActor
    static func currentWordRange(in textView: NSTextView) -> NSRange {
        let selectedRange = textView.selectedRange()
        let source = textView.string as NSString
        var start = min(selectedRange.location, source.length)
        var end = start

        while start > 0, isCompletionCharacter(source.character(at: start - 1)) {
            start -= 1
        }

        while end < source.length, isCompletionCharacter(source.character(at: end)) {
            end += 1
        }

        return NSRange(location: start, length: end - start)
    }

    private static func isCompletionCharacter(_ character: unichar) -> Bool {
        guard let scalar = UnicodeScalar(UInt32(character)) else {
            return false
        }

        return triggerCharacters.contains(scalar)
    }
}

private enum MermaidFormatter {
    private static let indentUnit = "    "

    static func format(_ source: String) -> String {
        var indentLevel = 0
        var formattedLines: [String] = []

        for rawLine in source.replacingOccurrences(of: "\t", with: indentUnit).components(separatedBy: .newlines) {
            let trimmedLine = rawLine.trimmingCharacters(in: .whitespaces)

            guard !trimmedLine.isEmpty else {
                if formattedLines.last?.isEmpty == false {
                    formattedLines.append("")
                }
                continue
            }

            if shouldOutdentBeforeLine(trimmedLine) {
                indentLevel = max(0, indentLevel - 1)
            }

            formattedLines.append(String(repeating: indentUnit, count: indentLevel) + trimmedLine)

            if shouldIndentAfterLine(trimmedLine) {
                indentLevel += 1
            }
        }

        return formattedLines.joined(separator: "\n")
    }

    static func indentationForNewLine(after line: String) -> String {
        let existingIndent = line.prefix { $0 == " " || $0 == "\t" }
        let trimmedLine = line.trimmingCharacters(in: .whitespaces)
        let extraIndent = shouldIndentAfterLine(trimmedLine) ? indentUnit : ""
        return String(existingIndent) + extraIndent
    }

    private static func shouldOutdentBeforeLine(_ line: String) -> Bool {
        let lowercased = line.lowercased()
        return lowercased == "end" ||
            lowercased.hasPrefix("end ") ||
            lowercased == "else" ||
            lowercased.hasPrefix("else ") ||
            lowercased == "and" ||
            lowercased.hasPrefix("and ") ||
            lowercased == "}" ||
            lowercased.hasPrefix("} ")
    }

    private static func shouldIndentAfterLine(_ line: String) -> Bool {
        let lowercased = line.lowercased()
        return lowercased.hasPrefix("subgraph") ||
            lowercased.hasPrefix("loop") ||
            lowercased.hasPrefix("alt") ||
            lowercased.hasPrefix("else") ||
            lowercased.hasPrefix("opt") ||
            lowercased.hasPrefix("par") ||
            lowercased.hasPrefix("and") ||
            lowercased.hasPrefix("critical") ||
            lowercased.hasPrefix("break") ||
            lowercased.hasPrefix("rect") ||
            line.hasSuffix("{")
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
          --background: #f4f2fa;
          --surface: #fdfcfe;
          --text: #1e1533;
          --muted: #5b4d78;
          --line: #dcd4ee;
          --dot: rgba(88, 62, 140, 0.16);
          --accent: #5b21b6;
          --shadow: rgba(45, 25, 85, 0.14);
        }

        @media (prefers-color-scheme: dark) {
          :root {
            --background: #16101f;
            --surface: #221a30;
            --text: #f0e8ff;
            --muted: #b8a8d9;
            --line: #3d3258;
            --dot: rgba(196, 181, 253, 0.12);
            --accent: #a78bfa;
            --shadow: rgba(0, 0, 0, 0.4);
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
          color: #86198f;
          font: 13px/1.45 ui-monospace, "SF Mono", Menlo, Consolas, monospace;
        }

        @media (prefers-color-scheme: dark) {
          #error {
            color: #e879f9;
          }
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

        const isDark = matchMedia('(prefers-color-scheme: dark)').matches;
        mermaid.initialize({
          startOnLoad: false,
          securityLevel: 'loose',
          theme: 'base',
          themeVariables: isDark ? {
            darkMode: true,
            background: '#16101f',
            mainBkg: '#2d2640',
            secondBkg: '#221a30',
            tertiaryColor: '#3d3258',
            primaryColor: '#4c1d95',
            primaryTextColor: '#f0e8ff',
            primaryBorderColor: '#a78bfa',
            lineColor: '#c4b5fd',
            secondaryColor: '#5b21b6',
            tertiaryTextColor: '#ddd6fe',
            nodeBorder: '#a78bfa',
            clusterBkg: '#2d2640',
            titleColor: '#e9d5ff',
            edgeLabelBackground: '#2d2640',
            actorBkg: '#3d3258',
            actorBorder: '#a78bfa',
            actorTextColor: '#f0e8ff',
            signalColor: '#c4b5fd',
            labelBoxBkgColor: '#4c1d95',
            labelBoxBorderColor: '#a78bfa',
            labelTextColor: '#f0e8ff',
            loopTextColor: '#e9d5ff',
            activationBorderColor: '#a78bfa',
            activationBkgColor: '#5b21b6',
            sequenceNumberColor: '#1e1533'
          } : {
            darkMode: false,
            background: '#f4f2fa',
            mainBkg: '#ede9fe',
            secondBkg: '#f5f3ff',
            tertiaryColor: '#ddd6fe',
            primaryColor: '#ede9fe',
            primaryTextColor: '#1e1533',
            primaryBorderColor: '#7c3aed',
            lineColor: '#6d28d9',
            secondaryColor: '#ddd6fe',
            tertiaryTextColor: '#5b4d78',
            nodeBorder: '#7c3aed',
            clusterBkg: '#f5f3ff',
            titleColor: '#4c1d95',
            edgeLabelBackground: '#f5f3ff',
            actorBkg: '#ede9fe',
            actorBorder: '#7c3aed',
            actorTextColor: '#1e1533',
            signalColor: '#6d28d9',
            labelBoxBkgColor: '#ede9fe',
            labelBoxBorderColor: '#7c3aed',
            labelTextColor: '#1e1533',
            loopTextColor: '#4c1d95',
            activationBorderColor: '#7c3aed',
            activationBkgColor: '#ddd6fe',
            sequenceNumberColor: '#f5f3ff'
          }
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
