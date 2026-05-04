import AppKit

enum MermaidCompletions {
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
