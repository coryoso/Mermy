import SwiftUI

@main
struct MermyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let updaterController = UpdaterController()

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

                Button("New Tab") {
                    appDelegate.openNewTab()
                }
                .keyboardShortcut("t", modifiers: [.command])
            }

            CommandGroup(after: .pasteboard) {
                Button("Copy Mermaid Source") {
                    appDelegate.copyMermaidSourceFromKeyWindow()
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            }

            CommandGroup(after: .appInfo) {
                Button("Check for Updates...") {
                    updaterController.checkForUpdates()
                }
                .disabled(!updaterController.canCheckForUpdates)
            }
        }
    }
}
