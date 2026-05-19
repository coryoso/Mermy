import Foundation

enum MermaidSourceNormalizer {
    static func normalize(_ source: String) -> String {
        unwrapMarkdownFence(source) ?? source
    }

    private static func unwrapMarkdownFence(_ source: String) -> String? {
        let normalizedSource = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalizedSource.components(separatedBy: "\n")

        guard
            let firstContentIndex = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
            let lastContentIndex = lines.lastIndex(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
            firstContentIndex < lastContentIndex,
            isOpeningFence(lines[firstContentIndex]),
            isClosingFence(lines[lastContentIndex])
        else {
            return nil
        }

        return lines[(firstContentIndex + 1)..<lastContentIndex].joined(separator: "\n")
    }

    private static func isOpeningFence(_ line: String) -> Bool {
        let trimmedLine = line.trimmingCharacters(in: .whitespaces)
        guard trimmedLine.hasPrefix("```") else { return false }

        let language = trimmedLine
            .dropFirst(3)
            .trimmingCharacters(in: .whitespaces)
            .lowercased()

        return language.isEmpty || language == "mermaid" || language == "mmd"
    }

    private static func isClosingFence(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces) == "```"
    }
}
