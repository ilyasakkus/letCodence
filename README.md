<div align="center">

<img src="docs/assets/logo.svg" alt="LetCodence Logo" width="84" height="84" />

# LetCodence

**An open-source, native macOS IDE built with Rust and Swift 6.**  
Designed in the spirit of JetBrains IntelliJ IDEA's Islands Dark workflow—without a JVM or Electron runtime.

[![Platform](https://img.shields.io/badge/platform-macOS%2014.0%2B-1E1F22?style=flat-square&logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift 6](https://img.shields.io/badge/UI-Swift%206%20%2B%20AppKit-F05138?style=flat-square&logo=swift&logoColor=white)](macos/)
[![Rust Core](https://img.shields.io/badge/Core-Rust%20%2B%20Tree--sitter-DEA584?style=flat-square&logo=rust&logoColor=black)](core/)
[![FFI Bridge](https://img.shields.io/badge/Bridge-Mozilla%20UniFFI-3574F0?style=flat-square)](core/src/lib.rs)
[![License: MIT](https://img.shields.io/badge/License-MIT-57965C?style=flat-square)](LICENSE)

<br />

<a href="https://github.com/ilyasakkus/letCodence/releases/latest/download/LetCodence-macos-arm64.dmg">
  <img src="docs/assets/download-apple-silicon.svg" alt="Download for macOS Apple Silicon (M1–M6+ arm64)" height="56" />
</a>
&nbsp;&nbsp;
<a href="https://github.com/ilyasakkus/letCodence/releases/latest/download/LetCodence-macos-x86_64.dmg">
  <img src="docs/assets/download-intel.svg" alt="Download for macOS Intel (x86_64)" height="56" />
</a>

<sub>Requires <b>macOS 14.0 Sonoma</b> or newer • Native binaries for <b>Apple Silicon (M1–M6+ • arm64)</b> and <b>Intel (x86_64)</b></sub>

</div>

<br />

<div align="center">
  <img src="docs/screenshots/workspace-preview.png" alt="LetCodence IDE Workspace — Project Explorer, Multi-Tab Tree-sitter Editor, and Terminal" width="98%" />
  <br />
  <sub>Project Explorer with Git status badges, multi-tab Darcula editor powered by <code>ropey</code> + <code>Tree-sitter</code>, and integrated command runner</sub>
</div>

<br />

<div align="center">
  <img src="docs/screenshots/navigation-preview.png" alt="LetCodence IDE — AST Structure Outline, Multi-File Search, and BYOK AI Assistant" width="98%" />
  <br />
  <sub>Tree-sitter AST Structure Outline (<code>⌘7</code>), workspace-wide regex search results (<code>⌘⇧F</code>), and BYOK AI Assistant</sub>
</div>

---

## Current Status (`v0.2.0` Early Preview)

LetCodence is an active early-stage open-source project. Here is an honest breakdown of what works today versus what is still on the roadmap:

### Implemented Today
- **Workspace & Project Explorer (`⌘O`, `⌘1`):** Open any local folder on disk, browse directories with Git branch & file status (`M` / `U` / `A`) indicators, create new files (`⌘N`), and index workspaces via `.gitignore`-aware `ignore::WalkBuilder`.
- **Multi-Tab Native Code Editor:** AppKit `NSTextView` (TextKit 1) + synchronized `NSRulerView` line-number gutter, Darcula current-line highlight, auto-indentation, dirty-state indicators, and atomic save (`⌘S`).
- **`ropey::Rope` Buffer Engine:** Each open tab owns an independent thread-safe Rust `EditorEngine`. Edits stream across FFI as incremental UTF-16 ranges (`O(log N)`), preserving multi-byte UTF-8 text and emoji surrogate pairs.
- **Tree-sitter Syntax Highlighting & AST Structure (`⌘7`):** Real `tree-sitter` (`0.27`) highlighting and structural symbol extraction (`struct`, `class`, `enum`, `trait`/`protocol`, `impl`, `fn`/`func`) with live editor breadcrumbs across **Rust, Swift, Python, TypeScript, TSX, JavaScript, Go, Java, C, C++, Shell, TOML, JSON, HTML, CSS, and YAML**.
- **Fuzzy Go to File (`⌘⇧O`) & Find in Files (`⌘⇧F`):** Instant path fuzzy matching powered by `nucleo-matcher` and workspace-wide literal/regex search with click-to-jump line navigation.
- **Git Source Control Tool Window (`⌘9`):** Initialize repositories (`git init`), inspect modified/untracked files, stage/unstage individual or all changes, view unified file diffs in editor tabs, commit changes, and browse recent `git log` history.
- **Interactive PTY `zsh` Terminal (`⌘4`, `⌃R`):** Persistent macOS pseudo-terminal (`openpty` + `/bin/zsh -l -i`) loading your full `~/.zprofile` / `~/.zshrc` environment (`git`, `cargo`, `brew`, `node`, `python`, `swift`), preserving `cd` directory state, command history (`↑`/`↓`), and `^C` (`SIGINT`) job interruption.
- **BYOK AI Assistant (`⌘,`):** Bring-Your-Own-Key Rust client (`reqwest` + `tokio`) supporting local **Ollama** (`http://localhost:11434/v1`) and **OpenAI-compatible** `/v1/chat/completions` endpoints with optional active-file context.

### Not Built Yet (Roadmap)
- [ ] **LSP Client:** Autocomplete, hover documentation, inline compiler diagnostics, and cross-file go-to-definition
- [ ] **Full Terminal Grid Emulator:** Full `VT100`/`xterm` alternate-screen TUI support (e.g., `vim`/`htop` inside the panel)
- [ ] **Debugger Integration:** Native `LLDB` / Debug Adapter Protocol (`DAP`) breakpoints and variable inspection
- [ ] **Inline Gutter Diffs:** Side-by-side diff editor and merge conflict resolver

<br />

<div align="center">
  <img src="docs/screenshots/byok-settings.png" alt="LetCodence BYOK AI Settings Window" width="62%" />
  <br />
  <sub>Native Settings (<code>⌘,</code>) — Keys stay on your Mac and route directly through Rust <code>reqwest</code> + <code>tokio</code></sub>
</div>

---

## Keyboard Shortcuts

| Action | Shortcut |
| :--- | :--- |
| **Open Project Folder** | `⌘O` |
| **Go to File (Fuzzy Search)** | `⌘⇧O` |
| **Find in Files (Literal / Regex)** | `⌘⇧F` |
| **Save Active File** | `⌘S` |
| **New File** | `⌘N` |
| **Close Editor Tab** | `⌘W` |
| **Toggle Project Explorer** | `⌘1` |
| **Toggle Structure (AST Outline)** | `⌘7` |
| **Toggle Git / Commit Panel** | `⌘9` |
| **Toggle Terminal / Find Panel** | `⌘4` |
| **Run Selected Build Task** | `⌃R` |
| **AI Provider Settings (BYOK)** | `⌘,` |

---

## Architecture

```mermaid
flowchart LR
    subgraph macOS["macOS Frontend (Swift 6 Strict Concurrency)"]
        Shell["SwiftUI Islands Shell & Overlays"]
        Editor["AppKit CodeTextView + LineNumberGutterView"]
        State["@MainActor @Observable IdeState"]
    end

    subgraph FFI["FFI Bridge"]
        UniFFI["Mozilla UniFFI (Universal XCFramework)"]
    end

    subgraph Rust["Rust Core (letcodence-core)"]
        Rope["EditorEngine (ropey::Rope)"]
        TS["Tree-sitter Highlighter & AST Symbols"]
        WS["IdeWorkspace (ignore + nucleo + regex)"]
        AI["AiClient (tokio + reqwest BYOK)"]
    end

    Shell --> State
    Editor -- "UTF-16 Delta" --> State
    State <--> UniFFI
    UniFFI <--> Rope
    Rope --> TS
    UniFFI <--> WS
    UniFFI <--> AI
```

---

## Monorepo Structure

```text
LetCodence/
├── core/                         # Rust workspace (letcodence-core)
│   ├── Cargo.toml
│   └── src/
│       ├── lib.rs                # Multi-buffer EditorEngine & UniFFI exports
│       ├── syntax.rs             # Tree-sitter highlighting & AST symbol extraction
│       ├── workspace.rs          # File tree, ignore indexer, nucleo & regex search
│       ├── ai.rs                 # Async BYOK AI client (Ollama & OpenAI-compatible)
│       └── bin/
│           └── uniffi-bindgen.rs # Workspace-locked Swift binding generator
├── macos/                        # Native macOS app (Swift 6 / SwiftPM / Xcode)
│   ├── Package.swift
│   ├── Frameworks/               # Universal letcodence_coreFFI.xcframework
│   └── Sources/
│       ├── LetCodenceCore/       # Generated UniFFI Swift bindings
│       └── LetCodenceApp/        # Islands Dark UI, AppKit editor, overlays
├── scripts/
│   ├── build-rust.sh             # Compiles arm64 + x86_64 Rust -> .xcframework
│   └── build-app.sh              # Packages LetCodence.app & .dmg installers
├── docs/
│   ├── assets/                   # Vector logo & arm64 / x86_64 download badges
│   └── screenshots/              # Retina screenshots from the macOS build
├── LICENSE                       # MIT License
└── README.md
```

---

## Building from Source

### Prerequisites
- **macOS 14.0 (Sonoma)** or newer
- **Xcode 16+** with Swift 6 toolchain
- **Rust** via `rustup` (`aarch64-apple-darwin` and `x86_64-apple-darwin` targets)

### 1. Build the Rust Core & Universal XCFramework

```bash
git clone https://github.com/ilyasakkus/letCodence.git
cd letCodence

# Install Apple Silicon (arm64) & Intel (x86_64) Rust targets
rustup target add aarch64-apple-darwin x86_64-apple-darwin

# Run core engine unit tests (Rope UTF-16, Tree-sitter, Nucleo, Workspace search)
cargo test --manifest-path core/Cargo.toml --lib

# Build Universal XCFramework and Swift bindings
# (Pass --host-only during local development to build only your active CPU arch)
./scripts/build-rust.sh
```

### 2. Run in Development Mode

```bash
cd macos
swift run LetCodenceApp
```

Or open `macos/Package.swift` directly in **Xcode** (`open macos/Package.swift`) and press **`⌘R`**.

### 3. Package Native `.app` & `.dmg` Installers

```bash
# Apple Silicon (M1–M6+ • arm64)
./scripts/build-app.sh arm64

# Intel (x86_64)
./scripts/build-app.sh x86_64

# Launch native app bundle
open build/LetCodence.app
```

---

## License

Released under the [MIT License](LICENSE).
