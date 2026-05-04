import AppKit
import SwiftUI

struct MermaidCodeEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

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
        context.coordinator.textView = textView
        context.coordinator.applyHighlighting()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }
        context.coordinator.text = $text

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
        var isApplyingExternalChange = false
        private var isRequestingCompletion = false

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalChange, let textView else { return }
            text.wrappedValue = textView.string
            applyHighlighting()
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
}
