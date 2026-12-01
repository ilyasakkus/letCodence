import AppKit
import SwiftUI

/// Bridges a high-performance AppKit `NSTextView` + line-number ruler into SwiftUI.
struct NativeCodeEditorView: NSViewRepresentable {
    var viewModel: EditorViewModel

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 820, height: 600))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = EditorTheme.background

        // Explicit TextKit 1 stack for deterministic, synchronous glyph layout & gutter sync
        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(
            containerSize: NSSize(width: 820, height: CGFloat.greatestFiniteMagnitude)
        )
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        let textView = NSTextView(
            frame: NSRect(x: 0, y: 0, width: 820, height: 600),
            textContainer: textContainer
        )
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]

        // Code-editor typography & colors
        textView.font = EditorTheme.font
        textView.textColor = EditorTheme.plainText
        textView.backgroundColor = EditorTheme.background
        textView.insertionPointColor = NSColor.systemBlue
        textView.selectedTextAttributes = [
            .backgroundColor: NSColor.selectedContentBackgroundColor.withAlphaComponent(0.45)
        ]
        textView.textContainerInset = NSSize(width: 12, height: 14)
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true

        // Disable prose substitutions for source code editing
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false

        textView.string = viewModel.programmaticText
        SyntaxStyler.apply(to: textView)
        layoutManager.ensureLayout(for: textContainer)
        textView.delegate = context.coordinator

        scrollView.documentView = textView

        // Native AppKit vertical line-number gutter
        let gutter = LineNumberGutterView(textView: textView)
        scrollView.verticalRulerView = gutter
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true

        context.coordinator.textStorage = textStorage
        context.coordinator.textView = textView
        context.coordinator.gutterView = gutter
        context.coordinator.lastProgrammaticRevision = viewModel.programmaticRevision

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.viewModel = viewModel

        if context.coordinator.lastProgrammaticRevision != viewModel.programmaticRevision,
           let textView = context.coordinator.textView
        {
            context.coordinator.isApplyingProgrammaticUpdate = true
            textView.string = viewModel.programmaticText
            SyntaxStyler.apply(to: textView)
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            context.coordinator.isApplyingProgrammaticUpdate = false
            context.coordinator.lastProgrammaticRevision = viewModel.programmaticRevision
            context.coordinator.gutterView?.needsDisplay = true
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var viewModel: EditorViewModel
        // Strongly retain NSTextStorage (NSLayoutManager holds an unowned/weak reference to it)
        var textStorage: NSTextStorage?
        weak var textView: NSTextView?
        weak var gutterView: LineNumberGutterView?
        var lastProgrammaticRevision: Int = 0
        var isApplyingProgrammaticUpdate: Bool = false

        init(viewModel: EditorViewModel) {
            self.viewModel = viewModel
        }

        func textView(
            _ textView: NSTextView,
            shouldChangeTextIn affectedCharRange: NSRange,
            replacementString: String?
        ) -> Bool {
            guard !isApplyingProgrammaticUpdate, let replacementString else {
                return true
            }
            _ = viewModel.applyIncrementalEdit(range: affectedCharRange, replacement: replacementString)
            return true
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingProgrammaticUpdate, let textView else { return }
            viewModel.reconcileIfNeeded(currentEditorString: textView.string)
            SyntaxStyler.apply(to: textView)
            updateCursorPosition(in: textView)
            gutterView?.needsDisplay = true
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView else { return }
            updateCursorPosition(in: textView)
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

            viewModel.cursorLine = line
            viewModel.cursorColumn = column
        }
    }
}

@MainActor
private enum EditorTheme {
    static let font = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .regular)
    static let background = NSColor(calibratedRed: 0.11, green: 0.12, blue: 0.15, alpha: 1.0)
    static let gutterBackground = NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.13, alpha: 1.0)
    static let plainText = NSColor(calibratedRed: 0.90, green: 0.92, blue: 0.96, alpha: 1.0)
    static let keyword = NSColor(calibratedRed: 0.98, green: 0.47, blue: 0.68, alpha: 1.0)
    static let typeName = NSColor(calibratedRed: 0.45, green: 0.82, blue: 0.98, alpha: 1.0)
    static let string = NSColor(calibratedRed: 0.99, green: 0.76, blue: 0.45, alpha: 1.0)
    static let comment = NSColor(calibratedRed: 0.48, green: 0.54, blue: 0.64, alpha: 1.0)
}

/// Lightweight AppKit syntax highlighter for instant visual feedback before tree-sitter lands.
@MainActor
private enum SyntaxStyler {
    private static let rules: [(NSRegularExpression, NSColor)] = {
        let patterns: [(String, NSColor)] = [
            (#"\b(import|struct|class|enum|func|let|var|return|if|else|for|in|guard|try|catch|async|await)\b"#, EditorTheme.keyword),
            (#"\b(String|Int|UInt64|Bool|Foundation|WorkspaceEngine|Greeter)\b"#, EditorTheme.typeName),
            (#""[^"\n]*""#, EditorTheme.string),
            (#"//.*$"#, EditorTheme.comment),
        ]
        return patterns.compactMap { pattern, color in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else {
                return nil
            }
            return (regex, color)
        }
    }()

    static func apply(to textView: NSTextView) {
        guard let storage = textView.textStorage else { return }
        let fullRange = NSRange(location: 0, length: storage.length)
        guard fullRange.length > 0 else { return }

        storage.beginEditing()
        storage.setAttributes(
            [
                .font: EditorTheme.font,
                .foregroundColor: EditorTheme.plainText,
            ],
            range: fullRange
        )

        let source = storage.string
        for (regex, color) in rules {
            for match in regex.matches(in: source, options: [], range: fullRange) {
                storage.addAttribute(.foregroundColor, value: color, range: match.range)
            }
        }
        storage.endEditing()
    }
}

/// Lightweight AppKit line-number gutter synchronized with `NSTextView`.
@MainActor
final class LineNumberGutterView: NSRulerView {
    private weak var editorTextView: NSTextView?

    init(textView: NSTextView) {
        self.editorTextView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 48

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
        EditorTheme.gutterBackground.setFill()
        rect.fill()

        NSColor.white.withAlphaComponent(0.08).setStroke()
        let border = NSBezierPath()
        border.move(to: NSPoint(x: bounds.maxX - 0.5, y: bounds.minY))
        border.line(to: NSPoint(x: bounds.maxX - 0.5, y: bounds.maxY))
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

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: NSColor(calibratedRed: 0.46, green: 0.51, blue: 0.60, alpha: 1.0),
        ]

        if nsString.length == 0 {
            drawLineLabel("1", y: insetY - visibleRect.origin.y, attributes: attrs)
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

            drawLineLabel("\(lineNumber)", y: yPos, attributes: attrs)

            lineNumber += 1
            index = NSMaxRange(lineRange)
        }

        if nsString.length > 0, nsString.character(at: nsString.length - 1) == 10 {
            let extraRect = layoutManager.extraLineFragmentRect
            if extraRect.height > 0 {
                let yPos = extraRect.minY + insetY - visibleRect.origin.y
                drawLineLabel("\(lineNumber)", y: yPos, attributes: attrs)
            }
        }
    }

    private func drawLineLabel(_ text: String, y: CGFloat, attributes: [NSAttributedString.Key: Any]) {
        let label = text as NSString
        let size = label.size(withAttributes: attributes)
        let point = NSPoint(x: ruleThickness - size.width - 10, y: y + 1)
        label.draw(at: point, withAttributes: attributes)
    }
}
