<div align="center">

<img src="docs/assets/logo.svg" alt="LetCodence Logo" width="84" height="84" />

# LetCodence

**A lightweight, blazingly fast, native macOS IDE powered by Rust & Swift 6.**  
Built from the ground up as an open-source, zero-JVM alternative to heavy desktop IDEs.

[![Platform](https://img.shields.io/badge/platform-macOS%2014.0%2B-111827?style=flat-square&logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift 6](https://img.shields.io/badge/UI-Swift%206%20%2B%20AppKit-F05138?style=flat-square&logo=swift&logoColor=white)](macos/)
[![Rust Core](https://img.shields.io/badge/Core-Rust%20%2B%20Ropey-DEA584?style=flat-square&logo=rust&logoColor=black)](core/)
[![FFI Bridge](https://img.shields.io/badge/Bridge-Mozilla%20UniFFI-7C3AED?style=flat-square)](core/src/lib.rs)
[![License: MIT](https://img.shields.io/badge/License-MIT-10B981?style=flat-square)](LICENSE)

<br />

<a href="../../releases/latest/download/LetCodence-macos-arm64.dmg">
  <img src="docs/assets/download-apple-silicon.svg" alt="Download for macOS Apple Silicon (arm64)" height="56" />
</a>
&nbsp;&nbsp;
<a href="../../releases/latest/download/LetCodence-macos-x86_64.dmg">
  <img src="docs/assets/download-intel.svg" alt="Download for macOS Intel (x86_64)" height="56" />
</a>

<sub>Requires <b>macOS 14.0 Sonoma</b> or later • Native binaries for <b>Apple Silicon (M1 / M2 / M3 / M4)</b> &amp; <b>Intel</b></sub>

</div>

<br />

<div align="center">
  <img src="docs/screenshots/workspace-preview.png" alt="LetCodence Workspace Preview on macOS" width="96%" />
</div>

---

## Why LetCodence?

Modern developers shouldn't have to trade **multi-gigabyte RAM footprints** and **slow cold starts** for smart code editing. LetCodence splits responsibilities cleanly across native system boundaries:

- **100% Native macOS Frontend (`Swift 6` + `AppKit` + `SwiftUI`):** Pixel-accurate typography, direct `NSTextView` + TextKit glyph rendering, synchronized `NSRulerView` line numbers, ProMotion 120 Hz scrolling, and native Sonoma/Sequoia window chrome—zero Electron or JVM layers.
- **`O(log N)` Rope Core Engine (`Rust`):** Every keystroke streams as an incremental UTF-16 delta across FFI directly into `ropey::Rope`, keeping edits sub-millisecond even on large source files while handling Unicode scalars and emoji surrogate pairs accurately.
- **Type-Safe FFI (`UniFFI`):** Automated, memory-safe Rust ↔ Swift bindings packaged as a universal (`arm64` + `x86_64`) `.xcframework`.
- **BYOK (Bring Your Own Key) AI Ready:** Privacy-first async Rust client (`reqwest` + `tokio`) supporting both **Local Ollama** models (`http://localhost:11434/v1`) and **OpenAI-compatible** cloud endpoints without vendor lock-in or telemetry.

<div align="center">
  <img src="docs/screenshots/byok-settings.png" alt="LetCodence BYOK AI Settings Panel" width="68%" />
  <br />
  <sub>Native macOS Settings (<code>⌘,</code>) — Configure Local Ollama or OpenAI-compatible BYOK endpoints</sub>
</div>

---

## Architecture

```mermaid
flowchart LR
    subgraph macOS["macOS Native Frontend (Swift 6)"]
        UI["SwiftUI Workspace & Settings"]
        AK["AppKit NSTextView + Gutter"]
        VM["@MainActor @Observable ViewModel"]
    end

    subgraph Bridge["Zero-Boilerplate FFI"]
        UF["Mozilla UniFFI (.xcframework)"]
    end

    subgraph Core["Rust Core Engine (letcodence-core)"]
        RP["EditorEngine (ropey::Rope)"]
        AI["Async BYOK AI (reqwest + tokio)"]
        TS["Tree-sitter / LSP / Git (Planned)"]
    end

    UI --> VM
    AK -- "Incremental UTF-16 Delta" --> VM
    VM <--> UF
    UF <--> RP
    UF <--> AI
    RP -. "O(1) Rope Snapshot" .-> TS
```

| Layer | Technology | Responsibility |
| :--- | :--- | :--- |
| **Editor Surface** | `AppKit` (`NSTextView`, `NSRulerView`) | High-throughput text rendering, IME input, undo stack, line gutter |
| **Window & Panels** | `SwiftUI` + `Observation` (`Swift 6`) | Split-view layout, live telemetry bar, menus, `⌘,` settings |
| **FFI Bridge** | `Mozilla UniFFI` + `XCFramework` | Safe `Arc<T>` object handles, error mapping, async Rust futures |
| **Text Engine** | `Rust` + `ropey` | Thread-safe `RwLock<Rope>`, `O(log N)` edits, line/byte/char metrics |
| **AI Client** | `Rust` + `tokio` + `reqwest` | Local Ollama & OpenAI-compatible `/v1/chat/completions` transport |

---

## Monorepo Layout

```text
LetCodence/
├── core/                         # Rust workspace (letcodence-core)
│   ├── Cargo.toml
│   └── src/
│       ├── lib.rs                # Rope-backed EditorEngine & UniFFI exports
│       ├── ai.rs                 # BYOK AI client (OpenAI-compatible & Ollama)
│       └── bin/
│           └── uniffi-bindgen.rs # Workspace-locked Swift binding generator
├── macos/                        # Native macOS app (Swift 6 / SwiftPM / Xcode)
│   ├── Package.swift
│   ├── Frameworks/               # Universal letcodence_coreFFI.xcframework
│   └── Sources/
│       ├── LetCodenceCore/       # Generated UniFFI Swift wrapper
│       └── LetCodenceApp/        # Hybrid SwiftUI + AppKit IDE application
├── scripts/
│   ├── build-rust.sh             # Compiles arm64 + x86_64 Rust -> .xcframework
│   └── build-app.sh              # Packages native LetCodence.app & .dmg images
├── docs/
│   ├── assets/                   # Vector logos & architecture download badges
│   └── screenshots/              # Native macOS Retina screenshots
├── LICENSE                       # MIT License
└── README.md
```

---

## Getting Started (Build from Source)

### Prerequisites

- **macOS 14.0 (Sonoma)** or newer
- **Xcode 16+** (with Swift 6 toolchain & Command Line Tools)
- **Rust** (`rustup` with `aarch64-apple-darwin` and `x86_64-apple-darwin` targets)

### 1. Build the Rust Core & Universal XCFramework

```bash
# Clone the repository
git clone https://github.com/your-org/letCodence.git
cd letCodence

# Ensure both Apple Silicon & Intel Rust targets are installed
rustup target add aarch64-apple-darwin x86_64-apple-darwin

# Run Rust unit tests
cargo test --manifest-path core/Cargo.toml --lib

# Build universal XCFramework and generate Swift bindings
./scripts/build-rust.sh
```

> **Tip:** During rapid local iteration on a single Mac, pass `--host-only` (`./scripts/build-rust.sh --host-only`) to compile only your host CPU architecture.

### 2. Run in Development Mode

Launch directly from the terminal with Swift Package Manager:

```bash
cd macos
swift run LetCodenceApp
```

Or open the package natively in **Xcode** and press **`⌘R`**:

```bash
open macos/Package.swift
```

### 3. Package Release `.app` Bundle & `.dmg` Installer

Build standalone native release installers for **Apple Silicon (`arm64`)** or **Intel (`x86_64`)**:

```bash
# Package native Apple Silicon (M1 / M2 / M3 / M4) app & DMG
./scripts/build-app.sh arm64

# Package Intel (x86_64) app & DMG
./scripts/build-app.sh x86_64

# Launch the compiled native app bundle
open build/LetCodence.app
```

Artifacts are written to `build/`:
- `build/LetCodence.app`
- `build/LetCodence-macos-arm64.dmg`
- `build/LetCodence-macos-x86_64.dmg`

---

## Roadmap

- [x] Monorepo foundation (`Rust` workspace + `Swift 6` hybrid `AppKit`/`SwiftUI` shell)
- [x] `ropey::Rope` incremental UTF-16 text engine with live line/byte/char telemetry
- [x] Universal (`arm64` + `x86_64`) `.xcframework` & `.dmg` build pipeline
- [x] BYOK AI transport foundation (`Ollama` & `OpenAI-compatible` endpoints)
- [ ] Incremental `tree-sitter` syntax highlighting & symbol outline
- [ ] Workspace file tree backed by `AppKit` `NSOutlineView` & fast Rust file indexer (`ignore`)
- [ ] Built-in LSP client & inline diagnostics
- [ ] Native Git gutter diffing (`gix` / `libgit2`)

---

## License

Released under the [MIT License](LICENSE).
