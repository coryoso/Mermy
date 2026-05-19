import SwiftUI
import WebKit

struct MermaidWebView: NSViewRepresentable {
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
                let line: Int?
                if let value = body["line"] as? Int {
                    line = value
                } else if let value = body["line"] as? NSNumber {
                    line = value.intValue
                } else {
                    line = RenderStatus.issueLine(from: message)
                }

                DispatchQueue.main.async {
                    self.renderStatus.wrappedValue = isValid ? .valid : .invalid(message: message, line: line)
                }

            default:
                return
            }
        }
    }
}
