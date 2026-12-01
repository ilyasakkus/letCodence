import AppKit
import Foundation
import Observation
@preconcurrency import LetCodenceCore

enum LeftSidebarTool: String, CaseIterable {
    case project = "Project"
    case structure = "Structure"
}

enum BottomPanelTool: String, CaseIterable {
    case terminal = "Terminal"
    case findResults = "Find"
}

struct TreeRow: Identifiable {
    var id: String { node.path }
    let node: FileNode
    let depth: Int
    let isExpanded: Bool
}

struct ChatEntry: Identifiable {
    let id = UUID()
    let isUser: Bool
    let text: String
}

/// Represents a single open file tab backed by its own Rust `EditorEngine` (`ropey::Rope`).
@MainActor
@Observable
final class EditorTab: Identifiable {
    let id = UUID()
    let engine: EditorEngine

    var title: String
    var path: String?
    var relativePath: String
    var languageId: String
    var languageName: String
    var lineEnding: String
    var isDirty: Bool

    var lineCount: UInt64
    var charCount: UInt64
    var byteCount: UInt64
    var utf16Count: UInt64

    var cursorLine: Int = 1
    var cursorColumn: Int = 1

    var highlightSpans: [HighlightSpan] = []
    var symbols: [SymbolItem] = []

    var programmaticText: String
    var programmaticRevision: Int = 0
    var highlightRevision: Int = 0

    var pendingJumpUTF16Offset: Int?
    var jumpRevision: Int = 0

    init(filePath: String, rootPath: String) throws {
        let rustEngine = try EditorEngine.fromFile(path: filePath)
        let fileName = URL(fileURLWithPath: filePath).lastPathComponent
        self.engine = rustEngine
        self.path = filePath
        self.title = fileName
        if filePath.hasPrefix(rootPath + "/") {
            self.relativePath = String(filePath.dropFirst(rootPath.count + 1))
        } else {
            self.relativePath = fileName
        }

        let initialText = (try? rustEngine.getText()) ?? ""
        self.programmaticText = initialText

        let st = rustEngine.stats()
        self.languageId = st.languageId
        self.languageName = st.languageName
        self.lineEnding = st.lineEnding
        self.isDirty = st.isDirty
        self.lineCount = st.lineCount
        self.charCount = st.charCount
        self.byteCount = st.byteCount
        self.utf16Count = st.utf16Count

        refreshSyntaxAndSymbols()
    }

    init(untitledName: String, content: String, languageId: String = "swift") {
        let rustEngine = EditorEngine.withText(initialText: content)
        rustEngine.setLanguage(languageId: languageId)
        self.engine = rustEngine
        self.path = nil
        self.title = untitledName
        self.relativePath = untitledName
        self.programmaticText = content

        let st = rustEngine.stats()
        self.languageId = st.languageId
        self.languageName = st.languageName
        self.lineEnding = st.lineEnding
        self.isDirty = false
        self.lineCount = st.lineCount
        self.charCount = st.charCount
        self.byteCount = st.byteCount
        self.utf16Count = st.utf16Count

        refreshSyntaxAndSymbols()
    }

    var activeSymbol: SymbolItem? {
        let ln = UInt32(max(1, cursorLine))
        return symbols.last { sym in
            ln >= sym.line && ln <= max(sym.line, sym.endLine)
        }
    }

    var breadcrumbComponents: [String] {
        var parts = relativePath.split(separator: "/").map(String.init)
        if let sym = activeSymbol {
            parts.append(sym.name)
        }
        return parts
    }

    @discardableResult
    func applyIncrementalEdit(range: NSRange, replacement: String) -> Bool {
        guard range.location != NSNotFound, range.location >= 0, range.length >= 0 else {
            return false
        }
        do {
            let st = try engine.applyUtf16Edit(
                utf16Start: UInt64(range.location),
                utf16Len: UInt64(range.length),
                replacement: replacement
            )
            applyStats(st)
            return true
        } catch {
            return false
        }
    }

    func reconcileAndHighlight(currentEditorString: String) {
        if currentEditorString.utf16.count != Int(utf16Count) {
            if let st = try? engine.setText(text: currentEditorString) {
                applyStats(st)
            }
        }
        refreshSyntaxAndSymbols()
    }

    func refreshSyntaxAndSymbols() {
        highlightSpans = engine.highlightSpans()
        symbols = engine.symbols()
        highlightRevision &+= 1
    }

    func jumpToLine(_ line: UInt32) {
        let offset = engine.lineStartUtf16(lineNumber: line)
        pendingJumpUTF16Offset = Int(offset)
        cursorLine = Int(line)
        cursorColumn = 1
        jumpRevision &+= 1
    }

    func save() throws {
        let st = try engine.save()
        applyStats(st)
    }

    private func applyStats(_ st: DocumentStats) {
        lineCount = st.lineCount
        charCount = st.charCount
        byteCount = st.byteCount
        utf16Count = st.utf16Count
        isDirty = st.isDirty
        languageId = st.languageId
        languageName = st.languageName
        lineEnding = st.lineEnding
    }
}

/// Root observable state coordinator for the LetCodence IDE window.
@MainActor
@Observable
final class IdeState {
    private(set) var workspace: IdeWorkspace?
    private(set) var projectName: String = "Workspace"
    private(set) var rootPath: String = ""
    private(set) var gitBranch: String = ""
    private(set) var indexedFileCount: UInt32 = 0
    private(set) var engineVersion: String

    // Project Explorer Tree
    private(set) var treeRows: [TreeRow] = []
    private var expandedDirectories: Set<String> = []
    var selectedTreePath: String?

    // Multi-Tab Editor
    var tabs: [EditorTab] = []
    var activeTabID: UUID?

    // Tool Windows Layout
    var activeLeftTool: LeftSidebarTool? = .project
    var activeBottomTool: BottomPanelTool? = .terminal
    var isRightAiVisible: Bool = false

    // Overlays
    var isGoToFilePresented: Bool = false
    var goToFileQuery: String = ""
    private(set) var fuzzyMatches: [FuzzyFileMatch] = []

    var isFindInFilesPresented: Bool = false
    var findQuery: String = ""
    var findCaseSensitive: Bool = false
    var findUseRegex: Bool = false
    private(set) var searchMatches: [SearchMatch] = []

    // Run & Terminal
    var selectedRunCommand: String = "cargo test --manifest-path core/Cargo.toml --lib"
    let presetRunCommands: [String] = [
        "cargo test --manifest-path core/Cargo.toml --lib",
        "cargo check --manifest-path core/Cargo.toml",
        "git status --short --branch",
        "./scripts/build-rust.sh --host-only",
    ]
    var terminalInput: String = ""
    private(set) var terminalLog: String = ""
    private(set) var isRunningCommand: Bool = false

    // Status Bar
    private(set) var statusText: String = "Ready"
    var isSnapshotMode: Bool = false

    // BYOK AI Assistant
    var selectedProvider: AiProviderKind = .ollama
    var aiBaseUrl: String = "http://localhost:11434/v1"
    var aiModel: String = "qwen2.5-coder:7b"
    var aiApiKey: String = ""
    var includeActiveFileInPrompt: Bool = true
    var aiInput: String = ""
    private(set) var isAiBusy: Bool = false
    private(set) var aiChat: [ChatEntry] = [
        ChatEntry(
            isUser: false,
            text: "BYOK AI ready. Connect a local Ollama model or OpenAI-compatible key in Settings (⌘,) and ask about your active buffer."
        )
    ]

    var activeTab: EditorTab? {
        guard let activeTabID else { return tabs.first }
        return tabs.first { $0.id == activeTabID }
    }

    init(initialWorkspacePath: String? = nil) {
        self.engineVersion = coreVersion()

        let resolvedRoot = Self.resolveInitialWorkspace(explicit: initialWorkspacePath)
        openWorkspace(at: resolvedRoot)
    }

    private static func resolveInitialWorkspace(explicit: String?) -> String {
        if let explicit, FileManager.default.fileExists(atPath: explicit) {
            return explicit
        }

        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--workspace"), idx + 1 < args.count {
            let candidate = args[idx + 1]
            if FileManager.default.fileExists(atPath: candidate) {
                return candidate
            }
        }

        let repoCandidate = "/Users/ilyasakkus/Documents/letCodence"
        if FileManager.default.fileExists(atPath: repoCandidate) {
            return repoCandidate
        }

        if let saved = UserDefaults.standard.string(forKey: "LetCodence.lastWorkspace"),
           FileManager.default.fileExists(atPath: saved)
        {
            return saved
        }

        return FileManager.default.currentDirectoryPath
    }

    func openWorkspace(at path: String) {
        do {
            let ws = try IdeWorkspace.open(rootPath: path)
            self.workspace = ws
            self.rootPath = ws.rootPath()
            self.projectName = ws.projectName()
            self.gitBranch = ws.gitBranch()
            self.indexedFileCount = ws.indexedFileCount()
            UserDefaults.standard.set(self.rootPath, forKey: "LetCodence.lastWorkspace")

            expandedDirectories.removeAll()
            // Auto-expand primary source directories for immediate navigation
            for rel in ["core", "core/src", "macos", "macos/Sources", "macos/Sources/LetCodenceApp", "src", "Sources"] {
                let candidate = (self.rootPath as NSString).appendingPathComponent(rel)
                if FileManager.default.fileExists(atPath: candidate) {
                    expandedDirectories.insert(candidate)
                }
            }

            rebuildTreeRows()
            tabs.removeAll()
            activeTabID = nil

            openStarterProjectFiles()

            terminalLog = """
            LetCodence Integrated Terminal (\(engineVersion))
            Workspace: \(self.rootPath)  •  Indexed \(indexedFileCount) files
            Type any shell command below or press ▶ Run in the toolbar.
            ──────────────────────────────────────────────────────────────────────
            """
            statusText = "Indexed \(indexedFileCount) files"
            updateFuzzyResults()
        } catch {
            statusText = "Workspace open failed: \(error.localizedDescription)"
            if tabs.isEmpty {
                let fallback = EditorTab(
                    untitledName: "Scratchpad.swift",
                    content: "import Foundation\n\nprint(\"Open a project folder with ⌘O\")\n"
                )
                tabs = [fallback]
                activeTabID = fallback.id
            }
        }
    }

    private func openStarterProjectFiles() {
        let preferredRelPaths = [
            "core/src/syntax.rs",
            "core/src/lib.rs",
            "macos/Sources/LetCodenceApp/WorkspaceView.swift",
            "Cargo.toml",
            "Package.swift",
            "README.md",
        ]

        var openedCount = 0
        for rel in preferredRelPaths {
            let full = (rootPath as NSString).appendingPathComponent(rel)
            if FileManager.default.fileExists(atPath: full) {
                openFile(at: full)
                openedCount += 1
                if openedCount >= 3 { break }
            }
        }

        if openedCount == 0, let ws = workspace {
            for item in ws.fuzzyFindFiles(query: "", limit: 2) {
                openFile(at: item.path)
            }
        }

        if let first = tabs.first {
            activeTabID = first.id
            selectedTreePath = first.path
        }
    }

    func openFolderDialog() {
        let panel = NSOpenPanel()
        panel.title = "Open Project Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            openWorkspace(at: url.path)
        }
    }

    func toggleDirectory(_ node: FileNode) {
        guard node.isDir else {
            openFile(at: node.path)
            return
        }
        if expandedDirectories.contains(node.path) {
            expandedDirectories.remove(node.path)
        } else {
            expandedDirectories.insert(node.path)
        }
        rebuildTreeRows()
    }

    func rebuildTreeRows() {
        guard let ws = workspace else {
            treeRows = []
            return
        }
        var rows: [TreeRow] = []
        appendChildren(of: rootPath, depth: 0, workspace: ws, into: &rows)
        treeRows = rows
        gitBranch = ws.gitBranch()
        indexedFileCount = ws.indexedFileCount()
    }

    private func appendChildren(
        of dirPath: String,
        depth: Int,
        workspace: IdeWorkspace,
        into rows: inout [TreeRow]
    ) {
        guard let children = try? workspace.listDirectory(dirPath: dirPath) else { return }
        for node in children {
            let expanded = node.isDir && expandedDirectories.contains(node.path)
            rows.append(TreeRow(node: node, depth: depth, isExpanded: expanded))
            if expanded {
                appendChildren(of: node.path, depth: depth + 1, workspace: workspace, into: &rows)
            }
        }
    }

    func openFile(at path: String, jumpToLine: UInt32? = nil) {
        if let existing = tabs.first(where: { $0.path == path }) {
            activeTabID = existing.id
            selectedTreePath = path
            if let jumpToLine {
                existing.jumpToLine(jumpToLine)
            }
            return
        }

        do {
            let tab = try EditorTab(filePath: path, rootPath: rootPath)
            tabs.append(tab)
            activeTabID = tab.id
            selectedTreePath = path
            statusText = "Opened \(tab.relativePath)"
            if let jumpToLine {
                tab.jumpToLine(jumpToLine)
            }
        } catch {
            statusText = "Unable to open file: \(error.localizedDescription)"
        }
    }

    func closeTab(_ tabID: UUID) {
        guard let idx = tabs.firstIndex(where: { $0.id == tabID }) else { return }
        let wasActive = (activeTabID == tabID)
        tabs.remove(at: idx)

        if wasActive {
            if tabs.isEmpty {
                activeTabID = nil
            } else {
                let nextIdx = min(idx, tabs.count - 1)
                activeTabID = tabs[nextIdx].id
                selectedTreePath = tabs[nextIdx].path
            }
        }
    }

    func saveActiveTab() {
        guard let tab = activeTab else { return }
        if tab.path == nil {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = tab.title
            if panel.runModal() == .OK, let url = panel.url {
                if let st = try? tab.engine.saveAs(path: url.path) {
                    tab.path = url.path
                    tab.title = url.lastPathComponent
                    tab.isDirty = st.isDirty
                    tab.refreshSyntaxAndSymbols()
                    _ = try? workspace?.refreshIndex()
                    rebuildTreeRows()
                    statusText = "Saved \(tab.title)"
                }
            }
            return
        }

        do {
            try tab.save()
            _ = try? workspace?.refreshIndex()
            rebuildTreeRows()
            statusText = "Saved \(tab.relativePath)"
        } catch {
            statusText = "Save failed: \(error.localizedDescription)"
        }
    }

    func promptNewFile(inDirectory dirPath: String? = nil) {
        guard let ws = workspace else { return }
        let targetDir = dirPath ?? rootPath

        let alert = NSAlert()
        alert.messageText = "New File"
        alert.informativeText = "Create inside \((targetDir as NSString).lastPathComponent)/"
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        input.placeholderString = "example.rs"
        alert.accessoryView = input

        if alert.runModal() == .alertFirstButtonReturn {
            let name = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return }
            let fullPath = (targetDir as NSString).appendingPathComponent(name)
            do {
                try ws.createFile(path: fullPath, initialContent: "")
                expandedDirectories.insert(targetDir)
                rebuildTreeRows()
                openFile(at: fullPath)
            } catch {
                statusText = "Create failed: \(error.localizedDescription)"
            }
        }
    }

    func revealInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    // MARK: - Fuzzy Go to File (⌘⇧O)

    func presentGoToFile() {
        goToFileQuery = ""
        updateFuzzyResults()
        isGoToFilePresented = true
    }

    func updateFuzzyResults() {
        guard let ws = workspace else {
            fuzzyMatches = []
            return
        }
        fuzzyMatches = ws.fuzzyFindFiles(query: goToFileQuery, limit: 40)
    }

    // MARK: - Find in Files (⌘⇧F)

    func presentFindInFiles() {
        isFindInFilesPresented = true
        if !findQuery.isEmpty {
            performWorkspaceSearch()
        }
    }

    func performWorkspaceSearch() {
        guard let ws = workspace else { return }
        let q = findQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            searchMatches = []
            return
        }
        do {
            searchMatches = try ws.searchInFiles(
                query: q,
                caseSensitive: findCaseSensitive,
                useRegex: findUseRegex,
                maxResults: 300
            )
            statusText = "Found \(searchMatches.count) matches for '\(q)'"
        } catch {
            statusText = error.localizedDescription
            searchMatches = []
        }
    }

    // MARK: - Run & Terminal Execution

    func executeCommand(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let ws = workspace, !isRunningCommand else { return }

        if activeBottomTool == nil {
            activeBottomTool = .terminal
        }

        isRunningCommand = true
        statusText = "Running: \(trimmed)"
        terminalLog += "\n\n$ \(trimmed)\n"

        let startTime = ContinuousClock.now
        Task {
            let result: Result<CommandOutput, Error> = await Task.detached {
                Result { try ws.runCommand(commandLine: trimmed) }
            }.value

            let elapsed = ContinuousClock.now - startTime
            let secs = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
            let formattedSecs = String(format: "%.2fs", secs)

            switch result {
            case .success(let output):
                if !output.stdout.isEmpty {
                    terminalLog += output.stdout
                    if !output.stdout.hasSuffix("\n") { terminalLog += "\n" }
                }
                if !output.stderr.isEmpty {
                    terminalLog += output.stderr
                    if !output.stderr.hasSuffix("\n") { terminalLog += "\n" }
                }
                terminalLog += "[Process exited with code \(output.exitCode) in \(formattedSecs)]"
                statusText = output.exitCode == 0
                    ? "Command succeeded (\(formattedSecs))"
                    : "Command exited with code \(output.exitCode)"
            case .failure(let err):
                terminalLog += "Error: \(err.localizedDescription)\n"
                statusText = "Command failed"
            }

            isRunningCommand = false
            rebuildTreeRows()
        }
    }

    // MARK: - BYOK AI Assistant

    func sendAiMessage() {
        let prompt = aiInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isAiBusy else { return }

        aiInput = ""
        aiChat.append(ChatEntry(isUser: true, text: prompt))
        isAiBusy = true

        var fullPrompt = prompt
        if includeActiveFileInPrompt, let tab = activeTab, let code = try? tab.engine.getText(), !code.isEmpty {
            let snippet = String(code.prefix(6000))
            fullPrompt = "Active file (`\(tab.relativePath)`):\n```\(tab.languageId)\n\(snippet)\n```\n\nQuestion: \(prompt)"
        }

        let isOllama = (selectedProvider == .ollama)
        let baseUrlCopy = aiBaseUrl
        let apiKeyCopy: String? = aiApiKey.isEmpty ? nil : aiApiKey
        let modelCopy = aiModel
        let userContent = fullPrompt

        Task {
            do {
                let reply = try await Task.detached {
                    let cfg = AiProviderConfig(
                        provider: isOllama ? .ollama : .openAiCompatible,
                        baseUrl: baseUrlCopy,
                        apiKey: apiKeyCopy,
                        model: modelCopy
                    )
                    let client = try AiClient(config: cfg)
                    let messages = [
                        ChatMessage(
                            role: .system,
                            content: "You are a concise senior systems engineer inside the LetCodence macOS IDE."
                        ),
                        ChatMessage(role: .user, content: userContent),
                    ]
                    return try await client.complete(messages: messages)
                }.value
                aiChat.append(ChatEntry(isUser: false, text: reply))
            } catch {
                aiChat.append(ChatEntry(isUser: false, text: "AI Error: \(error.localizedDescription)"))
            }
            isAiBusy = false
        }
    }
}
