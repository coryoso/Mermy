import AppKit

@MainActor
enum MermaidSyntaxHighlighter {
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
