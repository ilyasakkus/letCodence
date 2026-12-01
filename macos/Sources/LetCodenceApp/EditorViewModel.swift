import Foundation
import Observation
@preconcurrency import LetCodenceCore

@MainActor
@Observable
final class EditorViewModel {
    static let starterSample = """
    // Merhaba Dünya! LetCodence IDE'ye hoş geldiniz.
    // Bu metin tamponu Rust tarafında `ropey::Rope` ile O(log N) karmaşıklıkta yönetiliyor.

    import Foundation

    struct Greeter {
        let ideName = "LetCodence"

        func greet(developer: String) -> String {
            "Merhaba \\(developer)! \\(ideName) Rust + Swift 6 üzerinde çalışıyor 🚀"
        }
    }

    let greeter = Greeter()
    print(greeter.greet(developer: "macOS Geliştiricisi"))
    """

    private let engine: EditorEngine

    // Rust `EditorEngine` üzerinden okunan gerçek zamanlı metrikler
    private(set) var lineCount: UInt64 = 1
    private(set) var charCount: UInt64 = 0
    private(set) var byteCount: UInt64 = 0
    private(set) var utf16Count: UInt64 = 0
    private(set) var engineVersion: String

    // İmleç konumu
    var cursorLine: Int = 1
    var cursorColumn: Int = 1

    // Programatik sıfırlama / dosya yükleme durumları için revizyon sayacı
    private(set) var programmaticText: String
    private(set) var programmaticRevision: Int = 0

    private(set) var statusMessage: String = "Hazır"

    // BYOK AI Ayarları (OpenAI-uyumlu & yerel Ollama)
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

    /// AppKit `NSTextView` üzerindeki artımlı UTF-16 düzenlemelerini doğrudan Rust `Rope` motoruna iletir.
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
            statusMessage = "Senkronize (Rope O(log N))"
            return true
        } catch {
            statusMessage = "Yeniden senkronize ediliyor..."
            return false
        }
    }

    /// Gerekli durumlarda tam metni Rust tamponuyla eşitler (ör. harici servis değişiklikleri).
    func reconcileIfNeeded(currentEditorString: String) {
        guard currentEditorString.utf16.count != Int(utf16Count) else { return }
        do {
            let stats = try engine.setText(text: currentEditorString)
            applyStats(stats)
            statusMessage = "Tampon eşitlendi"
        } catch {
            statusMessage = "Hata: \(error.localizedDescription)"
        }
    }

    func loadStarterTemplate() {
        replaceEntireDocument(with: Self.starterSample, message: "Örnek kod yüklendi")
    }

    func clearBuffer() {
        replaceEntireDocument(with: "", message: "Tampon temizlendi")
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
            statusMessage = "Hata: \(error.localizedDescription)"
        }
    }

    private func applyStats(_ stats: DocumentStats) {
        // Satır sayısını doğrudan Rust motorunun istatistik çıktısından günceller
        lineCount = stats.lineCount
        charCount = stats.charCount
        byteCount = stats.byteCount
        utf16Count = stats.utf16Count
    }
}
