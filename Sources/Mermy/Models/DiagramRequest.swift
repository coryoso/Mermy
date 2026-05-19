import Foundation

struct DiagramRequest {
    let title: String
    let definition: String
    let startsInEditMode: Bool
    let sourceURL: URL?

    init(title: String, definition: String, startsInEditMode: Bool = false, sourceURL: URL? = nil) {
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Mermaid Diagram" : title
        self.definition = MermaidSourceNormalizer.normalize(definition)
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
