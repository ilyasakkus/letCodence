import AppKit
import SwiftUI

/// Yüksek performanslı AppKit `NSTextView` + satır numarası cetvelini SwiftUI içine gömen köprü.
struct NativeCodeEditorView: NSViewRepresentable {
    var viewModel: EditorViewModel

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = NSColor.textBackgroundColor

        let contentSize = scrollView.contentSize
        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(
            containerSize: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        )
        textContainer.widthTracksTextView = false
        layoutManager.addTextContainer(textContainer)

        let textView = NSTextView(
            frame: NSRect(origin: .zero, size: contentSize),
            textContainer: textContainer
        )
        textView.minSize = NSSize(width: 0, height: contentSize.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.autoresizingMask = [.width, .height]

        // Kod editörü için tipografi ve metin davranışları
        textView.font = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .regular)
        textView.textColor = NSColor.textColor
        textView.backgroundColor = NSColor.textBackgroundColor
        textView.insertionPointColor = NSColor.controlAccentColor
        textView.textContainerInset = NSSize(width: 8, height: 12)
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true

        // Akıllı tırnak/tire ve otomatik düzeltmeleri kod yazımı için kapat
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false

        textView.string = viewModel.programmaticText
        textView.delegate = context.coordinator

        scrollView.documentView = textView

        // Sol kenar satır numarası cetveli (AppKit NSRulerView)
        let gutter = LineNumberGutterView(textView: textView)
        scrollView.verticalRulerView = gutter
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true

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
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            context.coordinator.isApplyingProgrammaticUpdate = false
            context.coordinator.lastProgrammaticRevision = viewModel.programmaticRevision
            context.coordinator.gutterView?.needsDisplay = true
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var viewModel: EditorViewModel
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

/// AppKit tabanlı hafif ve hızlı satır numarası cetveli.
@MainActor
final class LineNumberGutterView: NSRulerView {
    private weak var editorTextView: NSTextView?

    init(textView: NSTextView) {
        self.editorTextView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 44

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(boundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: textView.enclosingScrollView?.contentView
        )
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) kullanılmıyor")
    }

    @objc private func boundsDidChange(_ notification: Notification) {
        needsDisplay = true
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        rect.fill()

        NSColor.separatorColor.setStroke()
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
            .foregroundColor: NSColor.secondaryLabelColor,
        ]

        if nsString.length == 0 {
            drawLineLabel("1", y: insetY - visibleRect.origin.y, attributes: attrs)
            return
        }

        // Görünür alandan önceki satır sayısını hesapla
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

        // Metin '\n' ile bitiyorsa son boş satır numarasını da çiz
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
        let point = NSPoint(x: ruleThickness - size.width - 8, y: y + 1)
        label.draw(at: point, withAttributes: attributes)
    }
}
