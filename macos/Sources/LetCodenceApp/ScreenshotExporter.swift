import AppKit
import SwiftUI

/// Renders high-DPI Retina PNG screenshots of LetCodence windows for documentation.
@MainActor
enum ScreenshotExporter {
    static func captureAndExit(outputDirectory: String) async {
        let dirURL = URL(fileURLWithPath: outputDirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        // Allow SwiftUI NavigationSplitView and AppKit NSTextView/Gutter to finish layout
        try? await Task.sleep(for: .milliseconds(750))

        if let mainWindow = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 500 }) {
            mainWindow.appearance = NSAppearance(named: .darkAqua)
            mainWindow.displayIfNeeded()
            try? await Task.sleep(for: .milliseconds(250))

            let workspaceFile = dirURL.appendingPathComponent("workspace-preview.png")
            captureWindow(mainWindow, to: workspaceFile)
        }

        // Render BYOK AI Settings window snapshot
        let settingsViewModel = EditorViewModel()
        let settingsHost = NSHostingController(rootView: AiSettingsView(viewModel: settingsViewModel))
        let settingsWindow = NSWindow(contentViewController: settingsHost)
        settingsWindow.title = "LetCodence Settings — BYOK AI"
        settingsWindow.styleMask = [.titled, .closable, .miniaturizable]
        settingsWindow.appearance = NSAppearance(named: .darkAqua)
        settingsWindow.setContentSize(NSSize(width: 520, height: 290))
        settingsWindow.center()
        settingsWindow.makeKeyAndOrderFront(nil)
        settingsWindow.displayIfNeeded()

        try? await Task.sleep(for: .milliseconds(350))

        let settingsFile = dirURL.appendingPathComponent("byok-settings.png")
        captureWindow(settingsWindow, to: settingsFile)

        NSApp.terminate(nil)
    }

    private static func captureWindow(_ window: NSWindow, to outputURL: URL) {
        guard let targetView = window.contentView?.superview ?? window.contentView else { return }
        targetView.layoutSubtreeIfNeeded()

        let bounds = targetView.bounds
        guard bounds.width > 0, bounds.height > 0,
              let bitmapRep = targetView.bitmapImageRepForCachingDisplay(in: bounds)
        else { return }

        targetView.cacheDisplay(in: bounds, to: bitmapRep)

        // AppKit's `cacheDisplay` skips tiled `_NSTextViewBackingLayer` sublayers on modern macOS,
        // so composite any visible NSTextView's TextKit glyphs directly into the bitmap context.
        let textViews = findSubviews(ofType: NSTextView.self, in: targetView).filter { $0.frame.height > 100 }
        if !textViews.isEmpty, let baseCtx = NSGraphicsContext(bitmapImageRep: bitmapRep) {
            let cg = baseCtx.cgContext
            let flippedCtx = NSGraphicsContext(cgContext: cg, flipped: true)

            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = flippedCtx

            // Flip root coordinate origin to top-left of targetView (matching isFlipped == true)
            cg.saveGState()
            cg.translateBy(x: 0, y: bounds.height)
            cg.scaleBy(x: 1.0, y: -1.0)

            for tv in textViews {
                guard let lm = tv.layoutManager, let tc = tv.textContainer else { continue }
                lm.ensureLayout(for: tc)
                let visible = tv.visibleRect

                // Convert tv top-left & visible rect into top-left-origin targetView coordinates
                let topLeftInTargetUnflipped = tv.convert(NSPoint(x: 0, y: 0), to: targetView)
                let topLeftFlippedY = bounds.height - topLeftInTargetUnflipped.y

                let clipUnflipped = tv.convert(visible, to: targetView)
                let clipFlipped = CGRect(
                    x: clipUnflipped.origin.x,
                    y: bounds.height - clipUnflipped.maxY,
                    width: clipUnflipped.width,
                    height: clipUnflipped.height
                )

                cg.saveGState()
                cg.clip(to: clipFlipped)
                cg.translateBy(x: topLeftInTargetUnflipped.x, y: topLeftFlippedY)

                let glyphRange = lm.glyphRange(forBoundingRect: visible, in: tc)
                let originInTV = NSPoint(x: tv.textContainerOrigin.x, y: tv.textContainerOrigin.y)
                lm.drawBackground(forGlyphRange: glyphRange, at: originInTV)
                lm.drawGlyphs(forGlyphRange: glyphRange, at: originInTV)
                cg.restoreGState()
            }

            cg.restoreGState()
            NSGraphicsContext.restoreGraphicsState()
        }

        // Add rounded macOS window corners + subtle drop shadow on a clean dark canvas
        let padding: CGFloat = 28
        let canvasSize = NSSize(width: bounds.width + padding * 2, height: bounds.height + padding * 2)
        let finalImage = NSImage(size: canvasSize)

        finalImage.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high

        NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.12, alpha: 1.0).setFill()
        NSBezierPath(rect: NSRect(origin: .zero, size: canvasSize)).fill()

        let windowRect = NSRect(x: padding, y: padding, width: bounds.width, height: bounds.height)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
        shadow.shadowOffset = NSSize(width: 0, height: -10)
        shadow.shadowBlurRadius = 24
        shadow.set()

        NSColor.windowBackgroundColor.setFill()
        let roundedClip = NSBezierPath(roundedRect: windowRect, xRadius: 11, yRadius: 11)
        roundedClip.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        roundedClip.addClip()
        bitmapRep.draw(in: windowRect)
        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.withAlphaComponent(0.14).setStroke()
        roundedClip.lineWidth = 1.0
        roundedClip.stroke()

        finalImage.unlockFocus()

        if let tiffData = finalImage.tiffRepresentation,
           let outRep = NSBitmapImageRep(data: tiffData),
           let pngData = outRep.representation(using: .png, properties: [:])
        {
            try? pngData.write(to: outputURL, options: .atomic)
        }
    }

    private static func findSubviews<T: NSView>(ofType type: T.Type, in root: NSView) -> [T] {
        var result: [T] = []
        if let match = root as? T {
            result.append(match)
        }
        for child in root.subviews {
            result.append(contentsOf: findSubviews(ofType: type, in: child))
        }
        return result
    }
}
