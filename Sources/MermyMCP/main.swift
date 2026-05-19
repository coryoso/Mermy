import Foundation

private let serverName = "mermy"
private let serverVersion = "0.1.0"
private let appBundleID = "com.corneliuscarl.Mermy"

private struct DiagramOpener {
    let repoRoot: URL
    let appURL: URL
    let requestsURL: URL

    init() {
        let environment = ProcessInfo.processInfo.environment
        let rootPath = environment["MERMY_REPO_ROOT"] ?? URL(fileURLWithPath: CommandLine.arguments[0])
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .path

        repoRoot = URL(fileURLWithPath: rootPath)
        appURL = URL(fileURLWithPath: environment["MERMY_APP_PATH"] ?? repoRoot.appendingPathComponent("build/Mermy.app").path)
        requestsURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Mermy/Requests", isDirectory: true)
    }

    func open(definition: String, title: String?) throws -> URL {
        let title = title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? title! : "Mermaid Diagram"
        let fileURL = try writeDiagram(MermaidSourceNormalizer.normalize(definition))
        let url = mermyURL(fileURL: fileURL, title: title)

        _ = run(
            "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
            ["-f", appURL.path]
        )

        if !run("/usr/bin/open", [url.absoluteString]) {
            guard run("/usr/bin/open", ["-n", appURL.path, "--args", "--file", fileURL.path, "--title", title]) else {
                throw MCPError(code: -32000, message: "Unable to open \(appBundleID) at \(appURL.path)")
            }
        }

        return fileURL
    }

    private func writeDiagram(_ definition: String) throws -> URL {
        try FileManager.default.createDirectory(at: requestsURL, withIntermediateDirectories: true)

        let timestamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: ".", with: "-")
        let fileURL = requestsURL.appendingPathComponent("\(timestamp)-\(UUID().uuidString).mmd")
        try definition.write(to: fileURL, atomically: true, encoding: .utf8)
        return fileURL
    }

    private func mermyURL(fileURL: URL, title: String) -> URL {
        var components = URLComponents()
        components.scheme = "mermy"
        components.host = "show"
        components.queryItems = [
            URLQueryItem(name: "file", value: fileURL.path),
            URLQueryItem(name: "title", value: title)
        ]
        return components.url!
    }

    private func run(_ launchPath: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
}

private struct MCPError: Error {
    let code: Int
    let message: String
}

private final class MCPServer {
    private let opener = DiagramOpener()
    private var buffer = Data()

    func run() {
        while true {
            let chunk = FileHandle.standardInput.availableData
            if chunk.isEmpty {
                break
            }

            buffer.append(chunk)
            while let message = nextMessage() {
                handle(message)
            }
        }
    }

    private func nextMessage() -> Data? {
        let delimiter = Data("\r\n\r\n".utf8)
        guard let headerRange = buffer.range(of: delimiter) else {
            return nil
        }

        let headerData = buffer.subdata(in: 0..<headerRange.lowerBound)
        guard
            let header = String(data: headerData, encoding: .utf8),
            let contentLength = contentLength(from: header)
        else {
            buffer.removeSubrange(0..<headerRange.upperBound)
            return nil
        }

        let bodyStart = headerRange.upperBound
        let bodyEnd = bodyStart + contentLength
        guard buffer.count >= bodyEnd else {
            return nil
        }

        let body = buffer.subdata(in: bodyStart..<bodyEnd)
        buffer.removeSubrange(0..<bodyEnd)
        return body
    }

    private func contentLength(from header: String) -> Int? {
        for line in header.components(separatedBy: "\r\n") {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, parts[0].lowercased() == "content-length" else {
                continue
            }
            return Int(parts[1])
        }
        return nil
    }

    private func handle(_ data: Data) {
        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let method = object["method"] as? String
        else {
            return
        }

        let hasID = object.keys.contains("id")
        let id = object["id"] ?? NSNull()

        do {
            switch method {
            case "initialize":
                guard hasID else { return }
                let params = object["params"] as? [String: Any]
                let protocolVersion = params?["protocolVersion"] as? String ?? "2025-06-18"
                sendResponse(id: id, result: [
                    "protocolVersion": protocolVersion,
                    "capabilities": [
                        "tools": [:]
                    ],
                    "serverInfo": [
                        "name": serverName,
                        "version": serverVersion
                    ]
                ])

            case "notifications/initialized", "notifications/cancelled":
                return

            case "ping":
                guard hasID else { return }
                sendResponse(id: id, result: [:])

            case "tools/list":
                guard hasID else { return }
                sendResponse(id: id, result: [
                    "tools": [
                        [
                            "name": "show_mermaid",
                            "title": "Show Mermaid Diagram",
                            "description": "Render a Mermaid diagram in a new Mermy macOS window with trackpad pan and pinch zoom.",
                            "inputSchema": [
                                "type": "object",
                                "properties": [
                                    "definition": [
                                        "type": "string",
                                        "minLength": 1,
                                        "description": "The Mermaid diagram definition to render."
                                    ],
                                    "title": [
                                        "type": "string",
                                        "description": "Window title for the rendered diagram."
                                    ]
                                ],
                                "required": ["definition"]
                            ]
                        ]
                    ]
                ])

            case "tools/call":
                guard hasID else { return }
                try handleToolCall(object, id: id)

            default:
                guard hasID else { return }
                throw MCPError(code: -32601, message: "Unknown method: \(method)")
            }
        } catch let error as MCPError {
            if hasID {
                sendError(id: id, code: error.code, message: error.message)
            }
        } catch {
            if hasID {
                sendError(id: id, code: -32000, message: String(describing: error))
            }
        }
    }

    private func handleToolCall(_ object: [String: Any], id: Any) throws {
        guard
            let params = object["params"] as? [String: Any],
            let name = params["name"] as? String
        else {
            throw MCPError(code: -32602, message: "Missing tool call parameters.")
        }

        guard name == "show_mermaid" else {
            throw MCPError(code: -32602, message: "Unknown tool: \(name)")
        }

        let arguments = params["arguments"] as? [String: Any] ?? [:]
        guard let definition = arguments["definition"] as? String, !definition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MCPError(code: -32602, message: "show_mermaid requires a non-empty definition string.")
        }

        let title = arguments["title"] as? String
        let fileURL = try opener.open(definition: definition, title: title)

        sendResponse(id: id, result: [
            "content": [
                [
                    "type": "text",
                    "text": "Opened Mermaid diagram in Mermy. Source saved at \(fileURL.path)"
                ]
            ]
        ])
    }

    private func sendResponse(id: Any, result: Any) {
        send([
            "jsonrpc": "2.0",
            "id": id,
            "result": result
        ])
    }

    private func sendError(id: Any, code: Int, message: String) {
        send([
            "jsonrpc": "2.0",
            "id": id,
            "error": [
                "code": code,
                "message": message
            ]
        ])
    }

    private func send(_ object: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(object),
              let body = try? JSONSerialization.data(withJSONObject: object) else {
            return
        }

        let header = Data("Content-Length: \(body.count)\r\n\r\n".utf8)
        FileHandle.standardOutput.write(header)
        FileHandle.standardOutput.write(body)
    }
}

private func selfTest() throws {
    let opener = DiagramOpener()
    let fileURL = try opener.open(
        definition: "flowchart LR\n  Codex --> MCP\n  MCP --> Mermy\n  Mermy --> Window",
        title: "Mermy Native MCP Self Test"
    )
    print("Opened self-test diagram from \(fileURL.path)")
}

if CommandLine.arguments.contains("--self-test") {
    do {
        try selfTest()
    } catch {
        fputs("\(error)\n", stderr)
        exit(1)
    }
} else {
    MCPServer().run()
}
