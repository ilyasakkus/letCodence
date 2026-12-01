import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var ideState: IdeState?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .darkAqua)

        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let iconImage = NSImage(contentsOf: iconURL)
        {
            NSApp.applicationIconImage = iconImage
        }

        if let exportDir = Self.screenshotExportDirectory() {
            NSApp.activate()
            Task { @MainActor in
                await ScreenshotExporter.captureAndExit(outputDirectory: exportDir, state: self.ideState)
            }
            return
        }

        NSApp.activate()
    }

    func applicationWillTerminate(_ notification: Notification) {
        ideState?.terminal.stop()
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
    @State private var state = IdeState()

    var body: some Scene {
        WindowGroup("LetCodence") {
            WorkspaceView(state: state)
                .onAppear {
                    appDelegate.ideState = state
                }
        }
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New File…") {
                    state.promptNewFile()
                }
                .keyboardShortcut("n", modifiers: [.command])

                Button("Open Project Folder…") {
                    state.openFolderDialog()
                }
                .keyboardShortcut("o", modifiers: [.command])
            }

            CommandGroup(replacing: .saveItem) {
                Button("Save") {
                    state.saveActiveTab()
                }
                .keyboardShortcut("s", modifiers: [.command])

                Button("Close Tab") {
                    if let activeID = state.activeTab?.id {
                        state.closeTab(activeID)
                    }
                }
                .keyboardShortcut("w", modifiers: [.command])
            }

            CommandMenu("Navigate") {
                Button("Go to File…") {
                    state.presentGoToFile()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Button("Find in Files…") {
                    state.presentFindInFiles()
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Divider()

                Button("Project Tool Window") {
                    state.activeLeftTool = (state.activeLeftTool == .project) ? nil : .project
                }
                .keyboardShortcut("1", modifiers: [.command])

                Button("Structure Tool Window") {
                    state.activeLeftTool = (state.activeLeftTool == .structure) ? nil : .structure
                }
                .keyboardShortcut("7", modifiers: [.command])

                Button("Git / Commit Tool Window") {
                    state.activeLeftTool = (state.activeLeftTool == .git) ? nil : .git
                }
                .keyboardShortcut("9", modifiers: [.command])

                Button("Terminal Tool Window") {
                    state.activeBottomTool = (state.activeBottomTool == .terminal) ? nil : .terminal
                }
                .keyboardShortcut("4", modifiers: [.command])
            }

            CommandMenu("Build") {
                Button("Run Selected Task") {
                    state.executeCommand(state.selectedRunCommand)
                }
                .keyboardShortcut("r", modifiers: [.control])
            }
        }

        Settings {
            AiSettingsView(state: state)
        }
    }
}
