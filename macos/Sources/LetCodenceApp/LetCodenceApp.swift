import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)

        if let exportDir = Self.screenshotExportDirectory() {
            NSApp.appearance = NSAppearance(named: .darkAqua)
            NSApp.activate()
            Task { @MainActor in
                await ScreenshotExporter.captureAndExit(outputDirectory: exportDir)
            }
            return
        }

        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private static func screenshotExportDirectory() -> String? {
        let args = CommandLine.arguments
        guard let flagIdx = args.firstIndex(of: "--export-screenshots"),
              flagIdx + 1 < args.count
        else {
            return nil
        }
        return args[flagIdx + 1]
    }
}

@main
struct LetCodenceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var viewModel = EditorViewModel()

    var body: some Scene {
        WindowGroup("LetCodence") {
            WorkspaceView(viewModel: viewModel)
        }
        .defaultSize(width: 1080, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Reset Starter Sample") {
                    viewModel.loadStarterTemplate()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("Clear Editor Buffer") {
                    viewModel.clearBuffer()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
            }
        }

        Settings {
            AiSettingsView(viewModel: viewModel)
        }
    }
}
