import AppKit
import LetCodenceCore
import SwiftUI

/// Bridges a TextKit 1 `CodeTextView` + `LineNumberGutterView` with Rust Tree-sitter highlighting.
struct NativeCodeEditorView: NSViewRepresentable {
    var tab: EditorTab

    func makeCoordinator() -> Coordinator {
        Coordinator(tab: tab)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 860, height: 560))
        scrollView.clipsToBounds = true
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = IdeTheme.editorNSBg

        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(
            containerSize: NSSize(width: 860, height: CGFloat.greatestFiniteMagnitude)
        )
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        let textView = CodeTextView(
            frame: NSRect(x: 0, y: 0, width: 860, height: 560),
            textContainer: textContainer
        )
        textView.clipsToBounds = true
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]

        textView.font = IdeTheme.editorFont
        textView.textColor = IdeTheme.plainNSText
        textView.backgroundColor = IdeTheme.editorNSBg
        textView.insertionPointColor = NSColor(calibratedRed: 0.34, green: 0.66, blue: 0.96, alpha: 1.0)
        textView.selectedTextAttributes = [
            .backgroundColor: NSColor(calibratedRed: 0.13, green: 0.26, blue: 0.51, alpha: 0.85)
        ]
        textView.textContainerInset = NSSize(width: 12, height: 10)
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true

        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false

        let gutter = LineNumberGutterView(textView: textView)
        scrollView.documentView = textView
        scrollView.verticalRulerView = gutter
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true

        context.coordinator.textStorage = textStorage
        context.coordinator.textView = textView
        context.coordinator.gutterView = gutter
        textView.delegate = context.coordinator

        context.coordinator.loadFullDocument(from: tab)

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coord = context.coordinator
        let switchedTab = (coord.currentTabID != tab.id)
        coord.tab = tab

        if switchedTab || coord.lastProgrammaticRevision != tab.programmaticRevision {
            coord.loadFullDocument(from: tab)
        } else if coord.lastHighlightRevision != tab.highlightRevision, let tv = coord.textView {
            TreeSitterStyler.apply(spans: tab.highlightSpans, to: tv)
            coord.lastHighlightRevision = tab.highlightRevision
        }

        if coord.lastJumpRevision != tab.jumpRevision,
           let offset = tab.pendingJumpUTF16Offset,
           let tv = coord.textView
        {
            coord.lastJumpRevision = tab.jumpRevision
            let safeLoc = min(max(0, offset), (tv.string as NSString).length)
            let lineRange = (tv.string as NSString).lineRange(for: NSRange(location: safeLoc, length: 0))
            tv.setSelectedRange(NSRange(location: safeLoc, length: 0))
            tv.scrollRangeToVisible(lineRange)
            tv.needsDisplay = true
            coord.gutterView?.activeLine = tab.cursorLine
            coord.gutterView?.needsDisplay = true
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var tab: EditorTab
        var currentTabID: UUID
        var textStorage: NSTextStorage?
        weak var textView: CodeTextView?
        weak var gutterView: LineNumberGutterView?

        var lastProgrammaticRevision: Int = -1
        var lastHighlightRevision: Int = -1
        var lastJumpRevision: Int = -1
        var isApplyingProgrammaticUpdate: Bool = false

        init(tab: EditorTab) {
            self.tab = tab
            self.currentTabID = tab.id
        }

        func loadFullDocument(from targetTab: EditorTab) {
            guard let tv = textView else { return }
            isApplyingProgrammaticUpdate = true
            currentTabID = targetTab.id

            let text = (try? targetTab.engine.getText()) ?? targetTab.programmaticText
            tv.string = text
            TreeSitterStyler.apply(spans: targetTab.highlightSpans, to: tv)
            if let lm = tv.layoutManager, let tc = tv.textContainer {
                lm.ensureLayout(for: tc)
            }
            tv.setSelectedRange(NSRange(location: 0, length: 0))

            lastProgrammaticRevision = targetTab.programmaticRevision
            lastHighlightRevision = targetTab.highlightRevision
            isApplyingProgrammaticUpdate = false

            gutterView?.activeLine = targetTab.cursorLine
            gutterView?.needsDisplay = true
            tv.needsDisplay = true
        }

        func textView(
            _ textView: NSTextView,
            shouldChangeTextIn affectedCharRange: NSRange,
            replacementString: String?
        ) -> Bool {
            guard !isApplyingProgrammaticUpdate, let replacementString else {
                return true
            }
            _ = tab.applyIncrementalEdit(range: affectedCharRange, replacement: replacementString)
            return true
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingProgrammaticUpdate, let tv = textView else { return }
            tab.reconcileAndHighlight(currentEditorString: tv.string)
            TreeSitterStyler.apply(spans: tab.highlightSpans, to: tv)
            lastHighlightRevision = tab.highlightRevision
            updateCursorPosition(in: tv)
            gutterView?.needsDisplay = true
            tv.needsDisplay = true
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let tv = textView else { return }
            updateCursorPosition(in: tv)
            gutterView?.needsDisplay = true
            tv.needsDisplay = true
        }

        private func updateCursorPosition(in textView: NSTextView) {
            let nsString = textView.string as NSString
            let safeLocation = min(textView.selectedRange().location, nsString.length)
            let prefix = nsString.substring(to: safeLocation)

            var line = 1
            var lastNewlineIndex = prefix.startIndex
            for idx in prefix.indices where prefix[idx] == "\n" {
                line += 1
                lastNewlineIndex = prefix.index(after: idx)
            }
            let column = prefix.distance(from: lastNewlineIndex, to: prefix.endIndex) + 1

            tab.cursorLine = line
            tab.cursorColumn = column
            gutterView?.activeLine = line
        }
    }
}

/// Custom `NSTextView` providing Darcula active-line background highlight & smart indentation.
@MainActor
final class CodeTextView: NSTextView {
    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)

        guard let lm = layoutManager, textContainer != nil else { return }
        let nsStr = string as NSString
        let sel = selectedRange()
        guard sel.length == 0 else { return }

        let lineRect: NSRect
        if nsStr.length == 0 {
            lineRect = NSRect(x: 0, y: textContainerInset.height, width: bounds.width, height: 18)
        } else if sel.location == nsStr.length && nsStr.character(at: nsStr.length - 1) == 10 {
            let extra = lm.extraLineFragmentRect
            lineRect = NSRect(
                x: 0,
                y: extra.minY + textContainerInset.height,
                width: bounds.width,
                height: max(extra.height, 18)
            )
        } else {
            let clamped = min(sel.location, max(0, nsStr.length - 1))
            let glyphIdx = lm.glyphIndexForCharacter(at: clamped)
            let frag = lm.lineFragmentRect(forGlyphAt: glyphIdx, effectiveRange: nil)
            lineRect = NSRect(
                x: 0,
                y: frag.minY + textContainerInset.height,
                width: bounds.width,
                height: frag.height
            )
        }

        IdeTheme.currentLineNSBg.setFill()
        lineRect.intersection(bounds).intersection(rect).fill()
    }

    override func insertTab(_ sender: Any?) {
        insertText("    ", replacementRange: selectedRange())
    }

    override func insertNewline(_ sender: Any?) {
        let nsStr = string as NSString
        let sel = selectedRange()
        let lineRange = nsStr.lineRange(for: NSRange(location: sel.location, length: 0))
        let currentLine = nsStr.substring(with: NSRange(location: lineRange.location, length: sel.location - lineRange.location))

        let leadingSpaces = currentLine.prefix { $0 == " " || $0 == "\t" }
        let trimmed = currentLine.trimmingCharacters(in: .whitespaces)
        let extraIndent = (trimmed.hasSuffix("{") || trimmed.hasSuffix("(") || trimmed.hasSuffix("[") || trimmed.hasSuffix(":")) ? "    " : ""

        insertText("\n" + leadingSpaces + extraIndent, replacementRange: sel)
    }
}

/// Applies UTF-16 `HighlightSpan` tokens computed by Rust `tree-sitter-highlight`.
@MainActor
enum TreeSitterStyler {
    static func apply(spans: [HighlightSpan], to textView: NSTextView) {
        guard let storage = textView.textStorage else { return }
        let totalLen = storage.length
        guard totalLen > 0 else { return }

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 2.0

        storage.beginEditing()
        storage.setAttributes(
            [
                .font: IdeTheme.editorFont,
                .foregroundColor: IdeTheme.plainNSText,
                .paragraphStyle: paragraphStyle,
            ],
            range: NSRange(location: 0, length: totalLen)
        )

        for span in spans {
            let start = Int(span.utf16Start)
            let len = Int(span.utf16Len)
            if start >= 0, len > 0, start + len <= totalLen {
                let range = NSRange(location: start, length: len)
                storage.addAttribute(.foregroundColor, value: IdeTheme.tokenColor(for: span.kind), range: range)
                if span.kind == .keyword {
                    storage.addAttribute(.font, value: IdeTheme.editorBoldFont, range: range)
                }
            }
        }
        storage.endEditing()
    }
}

/// Synchronized AppKit line-number gutter with active-line emphasis.
@MainActor
final class LineNumberGutterView: NSRulerView {
    private weak var editorTextView: NSTextView?
    var activeLine: Int = 1

    init(textView: NSTextView) {
        self.editorTextView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 50
        self.clipsToBounds = true

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(boundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: textView.enclosingScrollView?.contentView
        )
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    @objc private func boundsDidChange(_ notification: Notification) {
        needsDisplay = true
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        // CRITICAL: On macOS 14+, NSView.clipsToBounds defaults to false across shared backing layers!
        // Always clamp background fill to `[0 .. ruleThickness]` so the ruler never overpaints sibling views.
        let clampedRect = NSRect(
            x: 0,
            y: max(0, rect.minY),
            width: ruleThickness,
            height: min(bounds.height, rect.height)
        )
        IdeTheme.gutterNSBg.setFill()
        clampedRect.fill()

        NSColor(calibratedWhite: 1.0, alpha: 0.06).setStroke()
        let border = NSBezierPath()
        border.move(to: NSPoint(x: ruleThickness - 0.5, y: clampedRect.minY))
        border.line(to: NSPoint(x: ruleThickness - 0.5, y: clampedRect.maxY))
        border.lineWidth = 1.0
        border.stroke()

        guard let textView = editorTextView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer
        else { return }

        let visibleRect = textView.visibleRect
        let glyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let nsString = textView.string as NSString
        let insetY = textView.textContainerInset.height

        let normalAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: NSColor(calibratedRed: 0.38, green: 0.40, blue: 0.44, alpha: 1.0),
        ]
        let activeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor(calibratedRed: 0.82, green: 0.84, blue: 0.88, alpha: 1.0),
        ]

        if nsString.length == 0 {
            drawLineLabel("1", y: insetY - visibleRect.origin.y, attributes: activeAttrs)
            return
        }

        var lineNumber = 1
        if charRange.location > 0 {
            let prefix = nsString.substring(to: charRange.location)
            lineNumber += prefix.reduce(into: 0) { count, ch in
                if ch == "\n" { count += 1 }
            }
        }

        var index = charRange.location
        let upperBound = NSMaxRange(charRange)

        while index < upperBound {
            let lineRange = nsString.lineRange(for: NSRange(location: index, length: 0))
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineRange.location)
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil)
            let yPos = lineRect.minY + insetY - visibleRect.origin.y

            let attrs = (lineNumber == activeLine) ? activeAttrs : normalAttrs
            drawLineLabel("\(lineNumber)", y: yPos, attributes: attrs)

            lineNumber += 1
            index = NSMaxRange(lineRange)
        }

        if nsString.length > 0, nsString.character(at: nsString.length - 1) == 10 {
            let extraRect = layoutManager.extraLineFragmentRect
            if extraRect.height > 0 {
                let yPos = extraRect.minY + insetY - visibleRect.origin.y
                let attrs = (lineNumber == activeLine) ? activeAttrs : normalAttrs
                drawLineLabel("\(lineNumber)", y: yPos, attributes: attrs)
            }
        }
    }

    private func drawLineLabel(_ text: String, y: CGFloat, attributes: [NSAttributedString.Key: Any]) {
        let label = text as NSString
        let size = label.size(withAttributes: attributes)
        let point = NSPoint(x: ruleThickness - size.width - 11, y: y + 1)
        label.draw(at: point, withAttributes: attributes)
    }
}
