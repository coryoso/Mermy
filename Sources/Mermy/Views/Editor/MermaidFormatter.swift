import Foundation

enum MermaidFormatter {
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
