import AppKit
import SwiftUI

/// Captures genuine live `NSWindow` Retina screenshots directly from the rendered AppKit/SwiftUI hierarchy.
@MainActor
enum ScreenshotExporter {
    static func captureAndExit(outputDirectory: String, state: IdeState?) async {
        let dirURL = URL(fileURLWithPath: outputDirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)

        try? await Task.sleep(for: .milliseconds(1000))

        if let mainWindow = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 500 }) {
            mainWindow.setContentSize(NSSize(width: 1280, height: 780))
            mainWindow.appearance = NSAppearance(named: .darkAqua)
            mainWindow.displayIfNeeded()
            try? await Task.sleep(for: .milliseconds(450))

            // 1. Live Workspace Window (Project Explorer + Multi-Tab Editor + PTY Terminal)
            captureLiveWindow(mainWindow, to: dirURL.appendingPathComponent("workspace-preview.png"))

            // 2. Live Structure Outline (⌘7) + Find Results + BYOK AI Assistant
            if let state {
                if state.tabs.count > 1 {
                    state.activeTabID = state.tabs[1].id
                }
                state.activeLeftTool = .structure
                state.findQuery = "HighlightSpan"
                state.performWorkspaceSearch()
                state.activeBottomTool = .findResults
                state.isRightAiVisible = true
                mainWindow.displayIfNeeded()
                try? await Task.sleep(for: .milliseconds(450))

                captureLiveWindow(mainWindow, to: dirURL.appendingPathComponent("navigation-preview.png"))
            }
        }

        // 3. Live BYOK AI Settings Window
        let settingsState = state ?? IdeState()
        let settingsHost = NSHostingController(rootView: AiSettingsView(state: settingsState))
        let settingsWindow = NSWindow(contentViewController: settingsHost)
        settingsWindow.title = "LetCodence Settings — BYOK AI"
        settingsWindow.styleMask = [.titled, .closable, .miniaturizable]
        settingsWindow.appearance = NSAppearance(named: .darkAqua)
        settingsWindow.setContentSize(NSSize(width: 520, height: 290))
        settingsWindow.makeKeyAndOrderFront(nil)
        settingsWindow.displayIfNeeded()

        try? await Task.sleep(for: .milliseconds(350))
        captureLiveWindow(settingsWindow, to: dirURL.appendingPathComponent("byok-settings.png"))

        NSApp.terminate(nil)
    }

    private static func captureLiveWindow(_ window: NSWindow, to outputURL: URL) {
        guard let root = window.contentView?.superview ?? window.contentView else { return }
        root.layoutSubtreeIfNeeded()
        let bounds = root.bounds
        guard bounds.width > 0, bounds.height > 0,
              let rep = root.bitmapImageRepForCachingDisplay(in: bounds)
        else { return }
        root.cacheDisplay(in: bounds, to: rep)

        let winImg = NSImage(size: bounds.size)
        winImg.addRepresentation(rep)

        let padding: CGFloat = 24
        let canvasSize = NSSize(width: bounds.width + padding * 2, height: bounds.height + padding * 2)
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

        let winRect = NSRect(x: padding, y: padding, width: bounds.width, height: bounds.height)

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
        winImg.draw(in: winRect)
        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.withAlphaComponent(0.14).setStroke()
        clip.lineWidth = 1.0
        clip.stroke()

        NSGraphicsContext.restoreGraphicsState()

        if let png = outRep.representation(using: .png, properties: [:]) {
            try? png.write(to: outputURL, options: .atomic)
        }
    }
}
