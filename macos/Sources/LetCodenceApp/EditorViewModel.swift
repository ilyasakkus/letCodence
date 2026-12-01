import Foundation
import Observation
@preconcurrency import LetCodenceCore

@MainActor
@Observable
final class EditorViewModel {
    static let starterSample = """
    // Welcome to LetCodence — Native macOS IDE powered by Rust & Swift 6.
    // Every keystroke syncs incrementally to `ropey::Rope` in O(log N) time.

    import Foundation

    struct WorkspaceEngine {
        let name = "LetCodence"
        let minimumOS = "macOS 14.0 Sonoma"

        func banner(for architecture: String) -> String {
            "Running \\(name) natively on \\(architecture) with zero JVM overhead 🚀"
        }
    }

    let engine = WorkspaceEngine()
    print(engine.banner(for: "Apple Silicon & Intel"))
    """

    private let engine: EditorEngine

    // Real-time metrics read directly from the Rust `EditorEngine`
    private(set) var lineCount: UInt64 = 1
    private(set) var charCount: UInt64 = 0
    private(set) var byteCount: UInt64 = 0
    private(set) var utf16Count: UInt64 = 0
    private(set) var engineVersion: String

    // Cursor coordinates
    var cursorLine: Int = 1
    var cursorColumn: Int = 1

    // Revision counter for programmatic resets / file loads
    private(set) var programmaticText: String
    private(set) var programmaticRevision: Int = 0

    private(set) var statusMessage: String = "Ready"

    // BYOK AI Configuration (OpenAI-compatible & Local Ollama)
    var selectedProvider: AiProviderKind = .ollama
    var aiBaseUrl: String = "http://localhost:11434/v1"
    var aiModel: String = "qwen2.5-coder:7b"
    var aiApiKey: String = ""

    init(initialText: String = EditorViewModel.starterSample) {
        let rustEngine = EditorEngine.withText(initialText: initialText)
        self.engine = rustEngine
        self.engineVersion = coreVersion()
        self.programmaticText = initialText

        let initialStats = rustEngine.stats()
        self.lineCount = initialStats.lineCount
        self.charCount = initialStats.charCount
        self.byteCount = initialStats.byteCount
        self.utf16Count = initialStats.utf16Count
    }

    /// Forwards incremental AppKit `NSTextView` UTF-16 edits directly to the Rust `Rope` buffer.
    @discardableResult
    func applyIncrementalEdit(range: NSRange, replacement: String) -> Bool {
        guard range.location != NSNotFound, range.location >= 0, range.length >= 0 else {
            return false
        }

        do {
            let stats = try engine.applyUtf16Edit(
                utf16Start: UInt64(range.location),
                utf16Len: UInt64(range.length),
                replacement: replacement
            )
            applyStats(stats)
            statusMessage = "Synced (Rope O(log N))"
            return true
        } catch {
            statusMessage = "Reconciling buffer..."
            return false
        }
    }

    /// Self-heals the Rust buffer if an external AppKit text service mutates storage directly.
    func reconcileIfNeeded(currentEditorString: String) {
        guard currentEditorString.utf16.count != Int(utf16Count) else { return }
        do {
            let stats = try engine.setText(text: currentEditorString)
            applyStats(stats)
            statusMessage = "Buffer reconciled"
        } catch {
            statusMessage = "Error: \(error.localizedDescription)"
        }
    }

    func loadStarterTemplate() {
        replaceEntireDocument(with: Self.starterSample, message: "Starter template loaded")
    }

    func clearBuffer() {
        replaceEntireDocument(with: "", message: "Buffer cleared")
    }

    private func replaceEntireDocument(with newText: String, message: String) {
        do {
            let stats = try engine.setText(text: newText)
            applyStats(stats)
            programmaticText = newText
            programmaticRevision &+= 1
            cursorLine = 1
            cursorColumn = 1
            statusMessage = message
        } catch {
            statusMessage = "Error: \(error.localizedDescription)"
        }
    }

    private func applyStats(_ stats: DocumentStats) {
        lineCount = stats.lineCount
        charCount = stats.charCount
        byteCount = stats.byteCount
        utf16Count = stats.utf16Count
    }
}
