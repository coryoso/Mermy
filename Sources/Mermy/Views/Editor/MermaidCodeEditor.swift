import AppKit
import SwiftUI

struct MermaidCodeEditor: NSViewRepresentable {
    @Binding var text: String
    let renderStatus: RenderStatus

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true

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
        let lineNumberView = MermaidLineNumberRulerView(scrollView: scrollView, textView: textView)
        lineNumberView.issueLine = renderStatus.invalidLine
        scrollView.verticalRulerView = lineNumberView

        context.coordinator.textView = textView
        context.coordinator.lineNumberView = lineNumberView
        context.coordinator.applyIssueLine(renderStatus.invalidLine)
        context.coordinator.applyHighlighting()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }
        context.coordinator.text = $text
        context.coordinator.applyIssueLine(renderStatus.invalidLine)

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
        fileprivate weak var lineNumberView: MermaidLineNumberRulerView?
        var isApplyingExternalChange = false
        private var isRequestingCompletion = false

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalChange, let textView else { return }
            text.wrappedValue = textView.string
            applyHighlighting()
            invalidateEditorChrome()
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

        func applyIssueLine(_ line: Int?) {
            (textView as? MermaidEditorTextView)?.issueLine = line
            lineNumberView?.issueLine = line
            invalidateEditorChrome()
        }

        private func invalidateEditorChrome() {
            textView?.needsDisplay = true
            lineNumberView?.needsDisplay = true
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
    var issueLine: Int? {
        didSet {
            guard issueLine != oldValue else { return }
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        drawIssueLineBackground(in: dirtyRect)
        super.draw(dirtyRect)
    }

    override func paste(_ sender: Any?) {
        guard let pastedString = NSPasteboard.general.string(forType: .string) else {
            super.paste(sender)
            return
        }

        let normalizedString = MermaidSourceNormalizer.normalize(pastedString)
        guard normalizedString != pastedString else {
            super.paste(sender)
            return
        }

        insertText(normalizedString, replacementRange: selectedRange())
    }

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

    private func drawIssueLineBackground(in rect: NSRect) {
        guard
            let issueLine,
            let textContainer,
            let layoutManager,
            let lineRange = characterRange(forLine: issueLine)
        else {
            return
        }

        layoutManager.ensureLayout(for: textContainer)

        let fillColor = NSColor.systemPink.withAlphaComponent(0.12)
        let strokeColor = NSColor.systemPink.withAlphaComponent(0.28)
        let visibleRect = visibleRect
        let origin = textContainerOrigin

        func drawHighlight(for lineRect: NSRect) {
            let highlightRect = NSRect(
                x: visibleRect.minX + 6,
                y: origin.y + lineRect.minY - 1,
                width: max(0, visibleRect.width - 12),
                height: lineRect.height + 2
            )

            guard highlightRect.intersects(rect) else { return }
            let path = NSBezierPath(roundedRect: highlightRect, xRadius: 4, yRadius: 4)
            fillColor.setFill()
            path.fill()
            strokeColor.setStroke()
            path.lineWidth = 1
            path.stroke()
        }

        if lineRange.length == 0, lineRange.location >= (string as NSString).length {
            let extraLineRect = layoutManager.extraLineFragmentRect
            if !extraLineRect.isEmpty {
                drawHighlight(for: extraLineRect)
            }
            return
        }

        let characterRange = NSRange(
            location: min(lineRange.location, (string as NSString).length),
            length: min(lineRange.length, max(0, (string as NSString).length - lineRange.location))
        )
        let glyphRange = layoutManager.glyphRange(forCharacterRange: characterRange, actualCharacterRange: nil)
        guard glyphRange.length > 0 else { return }

        layoutManager.enumerateLineFragments(forGlyphRange: glyphRange) { lineRect, _, _, _, _ in
            drawHighlight(for: lineRect)
        }
    }

    private func characterRange(forLine lineNumber: Int) -> NSRange? {
        guard lineNumber > 0 else { return nil }

        let source = string as NSString
        if source.length == 0 {
            return lineNumber == 1 ? NSRange(location: 0, length: 0) : nil
        }

        var currentLine = 1
        var index = 0

        while index < source.length {
            let lineRange = source.lineRange(for: NSRange(location: index, length: 0))
            if currentLine == lineNumber {
                return lineRange
            }

            guard lineRange.length > 0 else { break }
            index = NSMaxRange(lineRange)
            currentLine += 1
        }

        if index == source.length,
           source.length > 0,
           isNewlineCharacter(source.character(at: source.length - 1)),
           currentLine == lineNumber {
            return NSRange(location: source.length, length: 0)
        }

        return nil
    }
}

fileprivate final class MermaidLineNumberRulerView: NSRulerView {
    weak var textView: NSTextView?
    var issueLine: Int? {
        didSet {
            guard issueLine != oldValue else { return }
            needsDisplay = true
        }
    }

    private let numberAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
        .foregroundColor: NSColor.secondaryLabelColor
    ]

    private let issueAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold),
        .foregroundColor: NSColor.systemPink
    ]

    init(scrollView: NSScrollView, textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 46
        reservedThicknessForMarkers = 0
        needsDisplay = true
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard
            let textView,
            let textContainer = textView.textContainer,
            let layoutManager = textView.layoutManager
        else {
            return
        }

        NSColor.clear.setFill()
        rect.fill()

        layoutManager.ensureLayout(for: textContainer)

        let source = textView.string as NSString
        let lineStarts = Self.lineStartLocations(in: source)
        let visibleRect = textView.visibleRect
        let textOrigin = textView.textContainerOrigin
        let gutterWidth = bounds.width

        for (index, location) in lineStarts.enumerated() {
            guard let y = yPosition(forCharacterAt: location, textView: textView, layoutManager: layoutManager, textOrigin: textOrigin) else {
                continue
            }

            guard y >= visibleRect.minY - 24, y <= visibleRect.maxY + 24 else {
                continue
            }

            let lineNumber = index + 1
            let text = "\(lineNumber)" as NSString
            let attributes = lineNumber == issueLine ? issueAttributes : numberAttributes
            let size = text.size(withAttributes: attributes)
            let drawPoint = NSPoint(
                x: gutterWidth - size.width - 8,
                y: y - visibleRect.minY + 1
            )

            if lineNumber == issueLine {
                let markerRect = NSRect(x: 7, y: drawPoint.y + 4, width: 5, height: 5)
                NSColor.systemPink.setFill()
                NSBezierPath(ovalIn: markerRect).fill()
            }

            text.draw(at: drawPoint, withAttributes: attributes)
        }
    }

    private func yPosition(
        forCharacterAt location: Int,
        textView: NSTextView,
        layoutManager: NSLayoutManager,
        textOrigin: NSPoint
    ) -> CGFloat? {
        let sourceLength = (textView.string as NSString).length

        if location >= sourceLength {
            let extraLineRect = layoutManager.extraLineFragmentRect
            if !extraLineRect.isEmpty {
                return textOrigin.y + extraLineRect.minY
            }

            return nil
        }

        let glyphIndex = layoutManager.glyphIndexForCharacter(at: location)
        let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
        return textOrigin.y + lineRect.minY
    }

    private static func lineStartLocations(in source: NSString) -> [Int] {
        guard source.length > 0 else { return [0] }

        var starts = [0]
        var index = 0

        while index < source.length {
            let lineRange = source.lineRange(for: NSRange(location: index, length: 0))
            guard lineRange.length > 0 else { break }
            index = NSMaxRange(lineRange)

            if index < source.length {
                starts.append(index)
            }
        }

        if source.length > 0,
           isNewlineCharacter(source.character(at: source.length - 1)) {
            starts.append(source.length)
        }

        return starts
    }
}

private func isNewlineCharacter(_ character: unichar) -> Bool {
    character == 10 || character == 13 || character == 0x2028 || character == 0x2029 || character == 0x85
}
