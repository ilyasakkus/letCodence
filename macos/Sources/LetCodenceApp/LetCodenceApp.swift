import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // `swift run` ile terminalden başlatıldığında klavye odağını ve menü çubuğunu etkinleştirir
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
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
        .defaultSize(width: 1040, height: 680)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Örnek Kodu Sıfırla") {
                    viewModel.loadStarterTemplate()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Button("Editörü Temizle") {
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
