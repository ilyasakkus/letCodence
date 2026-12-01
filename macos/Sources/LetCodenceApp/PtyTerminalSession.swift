import Darwin
import Foundation
import Observation

/// Persistent interactive macOS pseudo-terminal (`openpty` + `/bin/zsh -l -i`) session.
/// Loads the user's full login & interactive shell environment (`~/.zprofile`, `~/.zshrc`,
/// Homebrew, Cargo, Node/NVM, Python, Java, Git, Swift, aliases) and preserves `cd` state.
@MainActor
@Observable
final class PtyTerminalSession {
    private(set) var outputText: String = ""
    private(set) var isAlive: Bool = false

    private var masterFD: Int32 = -1
    private var process: Process?
    private var readSource: DispatchSourceRead?

    private var commandHistory: [String] = []
    private var historyIndex: Int = 0

    func start(workingDirectory: String) {
        stop()

        var master: Int32 = -1
        var slave: Int32 = -1
        var win = winsize(ws_row: 32, ws_col: 120, ws_xpixel: 0, ws_ypixel: 0)

        guard openpty(&master, &slave, nil, nil, &win) == 0 else {
            outputText = "Failed to allocate macOS PTY.\n"
            return
        }

        // Set master descriptor non-blocking for smooth DispatchSource reads
        let flags = fcntl(master, F_GETFL)
        _ = fcntl(master, F_SETFL, flags | O_NONBLOCK)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        // `-l` loads login profile (~/.zprofile, /etc/zprofile), `-i` loads interactive (~/.zshrc)
        proc.arguments = ["-l", "-i"]

        let validDir = FileManager.default.fileExists(atPath: workingDirectory)
            ? workingDirectory
            : NSHomeDirectory()
        proc.currentDirectoryURL = URL(fileURLWithPath: validDir)

        var env = ProcessInfo.processInfo.environment
        let home = env["HOME"] ?? NSHomeDirectory()
        let basePath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["HOME"] = home
        env["SHELL"] = "/bin/zsh"
        env["TERM"] = "dumb"
        env["CLICOLOR"] = "0"
        env["NO_COLOR"] = "1"
        env["PROMPT_EOL_MARK"] = ""
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        env["PATH"] = "\(home)/.cargo/bin:/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:\(basePath)"
        proc.environment = env

        let slaveHandle = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        proc.standardInput = slaveHandle
        proc.standardOutput = slaveHandle
        proc.standardError = slaveHandle

        proc.terminationHandler = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.isAlive = false
            }
        }

        do {
            try proc.run()
            // Parent closes its copy of slave FD; child process owns it
            try? slaveHandle.close()
        } catch {
            close(master)
            outputText = "Failed to launch /bin/zsh: \(error.localizedDescription)\n"
            return
        }

        self.masterFD = master
        self.process = proc
        self.isAlive = true
        self.readSource = Self.makeNonisolatedReadSource(fd: master) { [weak self] chunk in
            Task { @MainActor [weak self] in
                self?.appendOutput(chunk)
            }
        }
    }

    nonisolated private static func makeNonisolatedReadSource(
        fd: Int32,
        onChunk: @escaping @Sendable (String) -> Void
    ) -> DispatchSourceRead {
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .global(qos: .userInteractive))
        source.setEventHandler {
            var buf = [UInt8](repeating: 0, count: 8192)
            var collected = Data()
            while true {
                let n = Darwin.read(fd, &buf, buf.count)
                if n > 0 {
                    collected.append(buf, count: n)
                } else {
                    break
                }
            }
            guard !collected.isEmpty else { return }
            let raw = String(decoding: collected, as: UTF8.self)
            let cleaned = Self.sanitizeTerminalStream(raw)
            onChunk(cleaned)
        }
        source.setCancelHandler {
            Darwin.close(fd)
        }
        source.resume()
        return source
    }

    func sendCommand(_ command: String) {
        if !isAlive {
            start(workingDirectory: NSHomeDirectory())
        }
        let trimmed = command.trimmingCharacters(in: .newlines)
        if !trimmed.isEmpty {
            commandHistory.append(trimmed)
            historyIndex = commandHistory.count
        }
        if trimmed == "clear" {
            outputText = ""
            writeRaw("\n")
            return
        }
        writeRaw(trimmed + "\n")
    }

    func changeDirectory(_ path: String) {
        guard isAlive, FileManager.default.fileExists(atPath: path) else {
            start(workingDirectory: path)
            return
        }
        let escaped = path.replacingOccurrences(of: "'", with: "'\\''")
        writeRaw("cd '\(escaped)'\n")
    }

    /// Sends Ctrl+C (`SIGINT` / `0x03`) to interrupt running foreground jobs.
    func sendInterrupt() {
        guard masterFD >= 0 else { return }
        var ctrlC: UInt8 = 0x03
        _ = Darwin.write(masterFD, &ctrlC, 1)
    }

    func clear() {
        outputText = ""
    }

    func previousHistoryCommand() -> String? {
        guard !commandHistory.isEmpty else { return nil }
        historyIndex = max(0, historyIndex - 1)
        return commandHistory[historyIndex]
    }

    func nextHistoryCommand() -> String? {
        guard !commandHistory.isEmpty else { return nil }
        if historyIndex + 1 < commandHistory.count {
            historyIndex += 1
            return commandHistory[historyIndex]
        }
        historyIndex = commandHistory.count
        return ""
    }

    func stop() {
        if let src = readSource {
            src.cancel()
            readSource = nil
        } else if masterFD >= 0 {
            Darwin.close(masterFD)
        }
        masterFD = -1

        if let proc = process, proc.isRunning {
            proc.terminate()
        }
        process = nil
        isAlive = false
    }

    private func writeRaw(_ text: String) {
        guard masterFD >= 0 else { return }
        let bytes = Array(text.utf8)
        bytes.withUnsafeBytes { ptr in
            guard let base = ptr.baseAddress else { return }
            _ = Darwin.write(masterFD, base, ptr.count)
        }
    }

    private func appendOutput(_ chunk: String) {
        guard !chunk.isEmpty else { return }
        outputText += chunk
        // Keep terminal scrollback bounded to last 120 KB for snappy UI
        if outputText.utf8.count > 120_000 {
            outputText = String(outputText.suffix(90_000))
        }
    }

    /// Strips raw ANSI CSI/OSC escape codes and `\r` carriage returns from zsh line-editor output.
    nonisolated private static func sanitizeTerminalStream(_ input: String) -> String {
        var s = input.replacingOccurrences(of: "\r\n", with: "\n")
        s = s.replacingOccurrences(of: "\r", with: "")

        // Remove OSC sequences: ESC ] ... (BEL or ESC \)
        if let oscRegex = try? NSRegularExpression(pattern: "\u{1B}\\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\\\)", options: []) {
            s = oscRegex.stringByReplacingMatches(in: s, options: [], range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
        }
        // Remove CSI sequences: ESC [ ... [A-Za-z] and private mode sequences
        if let csiRegex = try? NSRegularExpression(pattern: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]", options: []) {
            s = csiRegex.stringByReplacingMatches(in: s, options: [], range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
        }
        // Remove remaining standalone ESC character sequences (e.g. ESC = / ESC >)
        if let escRegex = try? NSRegularExpression(pattern: "\u{1B}[=>()][A-Za-z0-9]?", options: []) {
            s = escRegex.stringByReplacingMatches(in: s, options: [], range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
        }
        return s
    }
}
