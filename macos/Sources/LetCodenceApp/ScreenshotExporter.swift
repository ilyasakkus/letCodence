import AppKit
import SwiftUI

/// Exports high-DPI @2x Retina screenshots combining SwiftUI `ImageRenderer` with AppKit TextKit rendering.
@MainActor
enum ScreenshotExporter {
    static func captureAndExit(outputDirectory: String, state: IdeState?) async {
        let dirURL = URL(fileURLWithPath: outputDirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        let ideState = state ?? IdeState()
        ideState.isSnapshotMode = true
        try? await Task.sleep(for: .milliseconds(500))

        // 1. Primary IDE Workspace Screenshot (Project Explorer + Multi-Tab Tree-sitter Editor + Terminal)
        ideState.activeLeftTool = .project
        ideState.activeBottomTool = .terminal
        ideState.isRightAiVisible = false
        if let first = ideState.tabs.first {
            ideState.activeTabID = first.id
        }
        renderIdeSnapshot(
            state: ideState,
            windowTitle: "LetCodence — \(ideState.projectName)",
            size: NSSize(width: 1280, height: 780),
            to: dirURL.appendingPathComponent("workspace-preview.png")
        )

        // 2. Structure AST Outline (⌘7) + Multi-File Search Results + BYOK AI Assistant Screenshot
        if ideState.tabs.count > 1 {
            ideState.activeTabID = ideState.tabs[1].id
        }
        ideState.activeLeftTool = .structure
        ideState.findQuery = "HighlightSpan"
        ideState.performWorkspaceSearch()
        ideState.activeBottomTool = .findResults
        ideState.isRightAiVisible = true
        renderIdeSnapshot(
            state: ideState,
            windowTitle: "LetCodence — \(ideState.projectName) [Structure & Search]",
            size: NSSize(width: 1280, height: 780),
            to: dirURL.appendingPathComponent("navigation-preview.png")
        )

        // 3. BYOK AI Settings Window Snapshot
        renderSwiftUIWindowSnapshot(
            content: AiSettingsView(state: ideState),
            windowTitle: "LetCodence Settings — BYOK AI",
            size: NSSize(width: 520, height: 290),
            to: dirURL.appendingPathComponent("byok-settings.png")
        )

        NSApp.terminate(nil)
    }

    private static func renderIdeSnapshot(
        state: IdeState,
        windowTitle: String,
        size: NSSize,
        to outputURL: URL
    ) {
        let view = WorkspaceView(state: state)
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0
        guard let swiftUIImage = renderer.nsImage else { return }

        // Compute exact editor canvas rect inside WorkspaceView layout
        let topHeight: CGFloat = 39 + 34 + 25 // Header (39) + TabBar (34) + Breadcrumbs (25)
        let leftWidth: CGFloat = 39 + (state.activeLeftTool != nil ? 273 : 0)
        let rightWidth: CGFloat = state.isRightAiVisible ? 301 : 0
        let bottomHeight: CGFloat = 25 + (state.activeBottomTool != nil ? 196 : 0)

        let editorWidth = max(200, size.width - leftWidth - rightWidth)
        let editorHeight = max(160, size.height - topHeight - bottomHeight)
        // Unflipped AppKit coordinates (y=0 at bottom of WorkspaceView)
        let editorRect = NSRect(
            x: leftWidth,
            y: bottomHeight,
            width: editorWidth,
            height: editorHeight
        )

        composeMacWindowPNG(
            windowTitle: windowTitle,
            contentSize: size,
            baseSwiftUIImage: swiftUIImage,
            editorOverlay: state.activeTab.map { ($0, editorRect) },
            to: outputURL
        )
    }

    private static func renderSwiftUIWindowSnapshot<V: View>(
        content: V,
        windowTitle: String,
        size: NSSize,
        to outputURL: URL
    ) {
        // For grouped macOS Form settings, NSHostingController + cacheDisplay renders native controls cleanly
        let host = NSHostingController(rootView: content.environment(\.colorScheme, .dark))
        let win = NSWindow(contentViewController: host)
        win.title = windowTitle
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.appearance = NSAppearance(named: .darkAqua)
        win.setContentSize(size)
        win.displayIfNeeded()

        guard let targetView = win.contentView?.superview ?? win.contentView,
              let rep = targetView.bitmapImageRepForCachingDisplay(in: targetView.bounds)
        else { return }
        targetView.cacheDisplay(in: targetView.bounds, to: rep)

        let img = NSImage(size: targetView.bounds.size)
        img.addRepresentation(rep)

        writeShadowedWindowCard(windowImage: img, windowSize: targetView.bounds.size, to: outputURL)
    }

    private static func composeMacWindowPNG(
        windowTitle: String,
        contentSize: NSSize,
        baseSwiftUIImage: NSImage,
        editorOverlay: (tab: EditorTab, rect: NSRect)?,
        to outputURL: URL
    ) {
        let titlebarHeight: CGFloat = 28
        let fullWinSize = NSSize(width: contentSize.width, height: contentSize.height + titlebarHeight)

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(fullWinSize.width * 2),
            pixelsHigh: Int(fullWinSize.height * 2),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return }
        rep.size = fullWinSize

        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high

        // 1. Draw SwiftUI Workspace content
        baseSwiftUIImage.draw(
            in: NSRect(x: 0, y: 0, width: contentSize.width, height: contentSize.height)
        )

        // 2. Draw AppKit NSTextView + Gutter inside `editorRect` (ImageRenderer leaves NSViewRepresentable blank)
        if let (tab, edRect) = editorOverlay {
            drawEditorSurface(tab: tab, in: edRect, parentContext: ctx)
        }

        // 3. Draw native macOS Dark Titlebar + Traffic Lights at the top
        let titleRect = NSRect(x: 0, y: contentSize.height, width: fullWinSize.width, height: titlebarHeight)
        NSColor(calibratedRed: 0.145, green: 0.153, blue: 0.169, alpha: 1.0).setFill()
        titleRect.fill()

        NSColor(calibratedRed: 0.224, green: 0.231, blue: 0.251, alpha: 1.0).setFill()
        NSRect(x: 0, y: contentSize.height, width: fullWinSize.width, height: 1).fill()

        let trafficColors: [NSColor] = [
            NSColor(calibratedRed: 1.00, green: 0.37, blue: 0.34, alpha: 1.0),
            NSColor(calibratedRed: 1.00, green: 0.74, blue: 0.18, alpha: 1.0),
            NSColor(calibratedRed: 0.16, green: 0.78, blue: 0.25, alpha: 1.0),
        ]
        for (i, color) in trafficColors.enumerated() {
            color.setFill()
            let dotRect = NSRect(
                x: 14 + CGFloat(i) * 20,
                y: contentSize.height + 8,
                width: 12,
                height: 12
            )
            NSBezierPath(ovalIn: dotRect).fill()
        }

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor(calibratedWhite: 0.72, alpha: 1.0),
        ]
        let nsTitle = windowTitle as NSString
        let tSize = nsTitle.size(withAttributes: titleAttrs)
        nsTitle.draw(
            at: NSPoint(
                x: (fullWinSize.width - tSize.width) / 2,
                y: contentSize.height + (titlebarHeight - tSize.height) / 2
            ),
            withAttributes: titleAttrs
        )

        NSGraphicsContext.restoreGraphicsState()

        let winImg = NSImage(size: fullWinSize)
        winImg.addRepresentation(rep)
        writeShadowedWindowCard(windowImage: winImg, windowSize: fullWinSize, to: outputURL)
    }

    private static func drawEditorSurface(
        tab: EditorTab,
        in edRect: NSRect,
        parentContext: NSGraphicsContext
    ) {
        let gutterWidth: CGFloat = 50
        let codeWidth = max(100, edRect.width - gutterWidth)

        // Editor & Gutter backgrounds
        IdeTheme.gutterNSBg.setFill()
        NSRect(x: edRect.minX, y: edRect.minY, width: gutterWidth, height: edRect.height).fill()

        IdeTheme.editorNSBg.setFill()
        NSRect(x: edRect.minX + gutterWidth, y: edRect.minY, width: codeWidth, height: edRect.height).fill()

        NSColor(calibratedWhite: 1.0, alpha: 0.06).setFill()
        NSRect(x: edRect.minX + gutterWidth - 1, y: edRect.minY, width: 1, height: edRect.height).fill()

        // Build offscreen TextKit 1 layout with exact Tree-sitter Darcula attributes
        let storage = NSTextStorage(string: (try? tab.engine.getText()) ?? tab.programmaticText)
        let lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(containerSize: NSSize(width: codeWidth - 24, height: CGFloat.greatestFiniteMagnitude))
        tc.lineFragmentPadding = 0
        lm.addTextContainer(tc)

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 2.0
        let fullRange = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.setAttributes(
            [
                .font: IdeTheme.editorFont,
                .foregroundColor: IdeTheme.plainNSText,
                .paragraphStyle: paragraphStyle,
            ],
            range: fullRange
        )
        for span in tab.highlightSpans {
            let start = Int(span.utf16Start)
            let len = Int(span.utf16Len)
            if start >= 0, len > 0, start + len <= storage.length {
                let r = NSRange(location: start, length: len)
                storage.addAttribute(.foregroundColor, value: IdeTheme.tokenColor(for: span.kind), range: r)
                if span.kind == .keyword {
                    storage.addAttribute(.font, value: IdeTheme.editorBoldFont, range: r)
                }
            }
        }
        storage.endEditing()
        lm.ensureLayout(for: tc)

        // Switch into a flipped coordinate context anchored at top-left of `edRect`
        let cg = parentContext.cgContext
        let flippedCtx = NSGraphicsContext(cgContext: cg, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = flippedCtx

        cg.saveGState()
        cg.clip(to: edRect)
        cg.translateBy(x: edRect.minX, y: edRect.maxY)
        cg.scaleBy(x: 1.0, y: -1.0)

        let insetX: CGFloat = gutterWidth + 12
        let insetY: CGFloat = 10
        let visibleBounds = NSRect(x: 0, y: 0, width: codeWidth - 24, height: edRect.height - insetY)
        let glyphRange = lm.glyphRange(forBoundingRect: visibleBounds, in: tc)

        // Highlight active line 1 background
        if storage.length > 0 {
            let firstFrag = lm.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
            IdeTheme.currentLineNSBg.setFill()
            NSRect(x: gutterWidth, y: insetY + firstFrag.minY, width: codeWidth, height: firstFrag.height).fill()
        }

        // Draw code glyphs
        lm.drawBackground(forGlyphRange: glyphRange, at: NSPoint(x: insetX, y: insetY))
        lm.drawGlyphs(forGlyphRange: glyphRange, at: NSPoint(x: insetX, y: insetY))

        // Draw synchronized line numbers
        let nsStr = storage.string as NSString
        let charRange = lm.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let normalAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: NSColor(calibratedRed: 0.38, green: 0.40, blue: 0.44, alpha: 1.0),
        ]
        let activeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor(calibratedRed: 0.85, green: 0.87, blue: 0.90, alpha: 1.0),
        ]

        var lineNum = 1
        var idx = charRange.location
        let upper = NSMaxRange(charRange)
        while idx < upper {
            let lineRange = nsStr.lineRange(for: NSRange(location: idx, length: 0))
            let gIdx = lm.glyphIndexForCharacter(at: lineRange.location)
            let frag = lm.lineFragmentRect(forGlyphAt: gIdx, effectiveRange: nil)
            let label = "\(lineNum)" as NSString
            let attrs = (lineNum == 1) ? activeAttrs : normalAttrs
            let sz = label.size(withAttributes: attrs)
            label.draw(
                at: NSPoint(x: gutterWidth - sz.width - 11, y: insetY + frag.minY + 1),
                withAttributes: attrs
            )
            lineNum += 1
            idx = NSMaxRange(lineRange)
        }

        cg.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func writeShadowedWindowCard(
        windowImage: NSImage,
        windowSize: NSSize,
        to outputURL: URL
    ) {
        let padding: CGFloat = 24
        let canvasSize = NSSize(width: windowSize.width + padding * 2, height: windowSize.height + padding * 2)

        guard let outRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(canvasSize.width * 2),
            pixelsHigh: Int(canvasSize.height * 2),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return }
        outRep.size = canvasSize

        guard let ctx = NSGraphicsContext(bitmapImageRep: outRep) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high

        NSColor(calibratedRed: 0.075, green: 0.082, blue: 0.102, alpha: 1.0).setFill()
        NSRect(origin: .zero, size: canvasSize).fill()

        let winRect = NSRect(x: padding, y: padding, width: windowSize.width, height: windowSize.height)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.6)
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        shadow.shadowBlurRadius = 24
        shadow.set()

        NSColor(calibratedRed: 0.118, green: 0.122, blue: 0.133, alpha: 1.0).setFill()
        let clip = NSBezierPath(roundedRect: winRect, xRadius: 11, yRadius: 11)
        clip.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        clip.addClip()
        windowImage.draw(in: winRect)
        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.withAlphaComponent(0.14).setStroke()
        clip.lineWidth = 1.0
        clip.stroke()

        NSGraphicsContext.restoreGraphicsState()

        if let pngData = outRep.representation(using: .png, properties: [:]) {
            try? pngData.write(to: outputURL, options: .atomic)
        }
    }
}
