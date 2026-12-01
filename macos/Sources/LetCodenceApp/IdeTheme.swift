import AppKit
import LetCodenceCore
import SwiftUI

/// JetBrains IntelliJ IDEA (Islands Dark / Darcula) color palette and iconography.
@MainActor
enum IdeTheme {
    // Window & Panel Chrome
    static let windowBg = Color(red: 0.118, green: 0.122, blue: 0.133)          // #1E1F22
    static let panelBg = Color(red: 0.169, green: 0.176, blue: 0.188)           // #2B2D30
    static let railBg = Color(red: 0.169, green: 0.176, blue: 0.188)            // #2B2D30
    static let elevatedBg = Color(red: 0.200, green: 0.208, blue: 0.224)        // #333539
    static let hoverBg = Color(red: 0.224, green: 0.235, blue: 0.255)           // #393C41
    static let selectionBg = Color(red: 0.180, green: 0.263, blue: 0.431)       // #2E436E
    static let border = Color(red: 0.224, green: 0.231, blue: 0.251)            // #393B40

    // Accents
    static let accentBlue = Color(red: 0.208, green: 0.455, blue: 0.941)        // #3574F0
    static let runGreen = Color(red: 0.341, green: 0.588, blue: 0.361)          // #57965C
    static let gitModified = Color(red: 0.847, green: 0.655, blue: 0.345)       // #D8A758
    static let gitUntracked = Color(red: 0.451, green: 0.725, blue: 0.467)      // #73B977

    // Typography
    static let textPrimary = Color(red: 0.863, green: 0.871, blue: 0.894)       // #DCDEE4
    static let textSecondary = Color(red: 0.580, green: 0.600, blue: 0.643)     // #9499A4
    static let textMuted = Color(red: 0.435, green: 0.455, blue: 0.494)         // #6F747E

    // AppKit Editor Colors (Darcula 2026)
    static let editorFont = NSFont.monospacedSystemFont(ofSize: 13.0, weight: .regular)
    static let editorBoldFont = NSFont.monospacedSystemFont(ofSize: 13.0, weight: .medium)
    static let editorNSBg = NSColor(calibratedRed: 0.118, green: 0.122, blue: 0.133, alpha: 1.0)
    static let gutterNSBg = NSColor(calibratedRed: 0.118, green: 0.122, blue: 0.133, alpha: 1.0)
    static let currentLineNSBg = NSColor(calibratedRed: 0.149, green: 0.157, blue: 0.180, alpha: 1.0)
    static let plainNSText = NSColor(calibratedRed: 0.737, green: 0.745, blue: 0.769, alpha: 1.0)

    static func tokenColor(for kind: HighlightKind) -> NSColor {
        switch kind {
        case .keyword:
            return NSColor(calibratedRed: 0.812, green: 0.557, blue: 0.427, alpha: 1.0) // #CF8E6D
        case .function, .method:
            return NSColor(calibratedRed: 0.337, green: 0.659, blue: 0.961, alpha: 1.0) // #56A8F5
        case .type:
            return NSColor(calibratedRed: 0.435, green: 0.686, blue: 0.741, alpha: 1.0) // #6FAFBD
        case .string:
            return NSColor(calibratedRed: 0.416, green: 0.671, blue: 0.451, alpha: 1.0) // #6AAB73
        case .number, .boolean:
            return NSColor(calibratedRed: 0.165, green: 0.675, blue: 0.722, alpha: 1.0) // #2AACB8
        case .comment:
            return NSColor(calibratedRed: 0.478, green: 0.494, blue: 0.522, alpha: 1.0) // #7A7E85
        case .macro, .attribute:
            return NSColor(calibratedRed: 0.733, green: 0.710, blue: 0.161, alpha: 1.0) // #BBB529
        case .property, .constant:
            return NSColor(calibratedRed: 0.780, green: 0.490, blue: 0.733, alpha: 1.0) // #C77DBB
        case .parameter:
            return NSColor(calibratedRed: 0.835, green: 0.718, blue: 0.471, alpha: 1.0) // #D5B778
        case .operator:
            return NSColor(calibratedRed: 0.737, green: 0.745, blue: 0.769, alpha: 1.0)
        case .tag:
            return NSColor(calibratedRed: 0.835, green: 0.718, blue: 0.471, alpha: 1.0)
        }
    }

    static func fileIcon(languageId: String, isDir: Bool, isExpanded: Bool = false) -> (symbol: String, color: Color) {
        if isDir {
            return (isExpanded ? "folder.fill" : "folder.fill", Color(red: 0.49, green: 0.62, blue: 0.78))
        }
        switch languageId {
        case "rust":
            return ("gearshape.2.fill", Color(red: 0.87, green: 0.52, blue: 0.33))
        case "swift":
            return ("swift", Color(red: 0.94, green: 0.42, blue: 0.24))
        case "python":
            return ("chevron.left.forwardslash.chevron.right", Color(red: 0.35, green: 0.68, blue: 0.92))
        case "typescript", "tsx":
            return ("t.square.fill", Color(red: 0.24, green: 0.56, blue: 0.93))
        case "javascript":
            return ("j.square.fill", Color(red: 0.93, green: 0.80, blue: 0.25))
        case "go":
            return ("g.square.fill", Color(red: 0.25, green: 0.78, blue: 0.88))
        case "java", "kotlin":
            return ("cup.and.saucer.fill", Color(red: 0.88, green: 0.48, blue: 0.32))
        case "toml", "yaml", "json":
            return ("slider.horizontal.3", Color(red: 0.56, green: 0.75, blue: 0.54))
        case "bash":
            return ("terminal.fill", Color(red: 0.44, green: 0.78, blue: 0.55))
        case "markdown":
            return ("doc.richtext", Color(red: 0.64, green: 0.58, blue: 0.88))
        case "html", "css":
            return ("globe", Color(red: 0.90, green: 0.48, blue: 0.42))
        default:
            return ("doc.text", textSecondary)
        }
    }

    static func symbolBadge(for kind: SymbolKind) -> (letter: String, color: Color) {
        switch kind {
        case .struct:
            return ("S", Color(red: 0.42, green: 0.68, blue: 0.94))
        case .class:
            return ("C", Color(red: 0.85, green: 0.62, blue: 0.34))
        case .enum:
            return ("E", Color(red: 0.72, green: 0.54, blue: 0.88))
        case .interface:
            return ("I", Color(red: 0.45, green: 0.78, blue: 0.52))
        case .impl:
            return ("T", Color(red: 0.44, green: 0.74, blue: 0.78))
        case .function:
            return ("f", Color(red: 0.82, green: 0.56, blue: 0.43))
        case .method:
            return ("m", Color(red: 0.34, green: 0.66, blue: 0.96))
        case .property:
            return ("p", Color(red: 0.78, green: 0.49, blue: 0.73))
        case .constant:
            return ("k", Color(red: 0.20, green: 0.72, blue: 0.75))
        case .module, .file:
            return ("M", textSecondary)
        }
    }
}
