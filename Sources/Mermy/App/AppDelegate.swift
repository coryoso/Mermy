import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private enum DiagramPlacement {
        case automatic
        case selectedTabGroup
    }

    private struct WindowRecord {
        let window: NSWindow
        let document: DiagramDocument
    }

    private let diagramTabbingIdentifier = "com.corneliuscarl.Mermy.diagram"
    private var windows: [String: WindowRecord] = [:]
    private var handledInitialRequest = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSWindow.allowsAutomaticWindowTabbing = true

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

    func openNewTab() {
        openDiagram(.init(title: "Mermy", definition: fallbackDiagram, startsInEditMode: true), placement: .selectedTabGroup)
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

    func copyMermaidSourceFromKeyWindow() {
        guard let document = keyWindowDocument else {
            NSSound.beep()
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(document.draftDefinition, forType: .string)
    }

    @discardableResult
    private func openDiagramURLs(_ urls: [URL]) -> Bool {
        var openedAnyDiagram = false

        for url in urls {
            guard let request = DiagramRequest(url: url) else { continue }
            handledInitialRequest = true
            openedAnyDiagram = true
            openDiagram(request, placement: .selectedTabGroup)
        }

        if !urls.isEmpty, !openedAnyDiagram {
            NSSound.beep()
        }

        return openedAnyDiagram
    }

    private func openDiagram(_ request: DiagramRequest, placement: DiagramPlacement = .automatic) {
        let identifier = UUID().uuidString
        let document = DiagramDocument(request: request)
        let rootView = DiagramWindowView(document: document)
        let hostingController = NSHostingController(rootView: rootView)
        let window = NSWindow(contentViewController: hostingController)

        window.identifier = NSUserInterfaceItemIdentifier(identifier)
        window.title = request.title
        window.setContentSize(NSSize(width: 1120, height: 780))
        window.minSize = NSSize(width: 520, height: 360)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = false
        window.titleVisibility = .visible
        window.toolbarStyle = .unified
        window.tabbingIdentifier = diagramTabbingIdentifier
        window.tabbingMode = .preferred
        window.isMovableByWindowBackground = true
        window.representedURL = request.sourceURL
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        windows[identifier] = WindowRecord(window: window, document: document)
        if placement == .selectedTabGroup, let tabGroupWindow = selectedDiagramWindow {
            tabGroupWindow.addTabbedWindow(window, ordered: .above)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private var selectedDiagramWindow: NSWindow? {
        guard let keyWindow = NSApp.keyWindow,
              keyWindow.tabbingIdentifier == diagramTabbingIdentifier else {
            return nil
        }

        return keyWindow
    }

    private var keyWindowDocument: DiagramDocument? {
        guard let identifier = NSApp.keyWindow?.identifier?.rawValue else { return nil }
        return windows[identifier]?.document
    }
}
