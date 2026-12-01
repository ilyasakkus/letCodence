# LetCodence

**LetCodence**, JetBrains IDE'lerine hafif, ultra hızlı ve tamamen native bir alternatif sunmayı hedefleyen açık kaynaklı bir **macOS IDE** projesidir.

## Mimari Genel Bakış

- **Ön Yüz (`macos/`):** Swift 6 (Strict Concurrency), yüksek performanslı metin editörü için **AppKit (`NSTextView`)** ve modern pencere/panel/ayarlar düzeni için **SwiftUI**. Minimum hedef: **macOS 14.0 (Sonoma)**.
- **Çekirdek Motor (`core/`):** Rust workspace (`letcodence-core`). $O(\log N)$ metin tamponu yönetimi (`ropey`), gelecekteki `tree-sitter` sözdizimi ayrıştırma, dosya indeksleme, Git ve LSP motoru.
- **FFI Köprüsü:** Mozilla **UniFFI** (proc-macro tabanlı güvenli Rust ↔ Swift köprüsü ve Universal `.xcframework` paketlemesi).
- **Yapay Zeka (BYOK):** Bring Your Own Key mimarisiyle OpenAI uyumlu API'lere ve yerel **Ollama** modellerine bağlanabilen soyutlanmış Rust istemci katmanı (`reqwest` + `tokio`).

## Monorepo Klasör Yapısı

```text
LetCodence/
├── core/                       # Rust çekirdek motoru (letcodence-core)
│   ├── Cargo.toml
│   └── src/
│       ├── lib.rs              # EditorEngine (ropey) & UniFFI ihracı
│       ├── ai.rs               # BYOK AI istemci soyutlaması (OpenAI / Ollama)
│       └── bin/
│           └── uniffi-bindgen.rs
├── macos/                      # Swift 6 macOS Native uygulaması (SPM / Xcode)
│   ├── Package.swift
│   ├── Frameworks/             # build-rust.sh tarafından üretilen .xcframework
│   └── Sources/
│       ├── LetCodenceCore/     # UniFFI tarafından üretilen Swift bağlamaları
│       └── LetCodenceApp/      # SwiftUI + AppKit hibrit IDE arayüzü
├── scripts/
│   └── build-rust.sh           # Universal (arm64 + x86_64) derleme ve XCFramework otomasyonu
├── LICENSE                     # MIT Lisansı
└── README.md
```

## Hızlı Başlangıç

```bash
# 1. Rust hedeflerini ekleyin
rustup target add aarch64-apple-darwin x86_64-apple-darwin

# 2. Rust motorunu derleyip XCFramework ve Swift binding'lerini üretin
chmod +x scripts/build-rust.sh
./scripts/build-rust.sh

# 3. macOS uygulamasını derleyip çalıştırın
cd macos
swift run LetCodenceApp
```

Alternatif olarak `open macos/Package.swift` komutuyla projeyi doğrudan **Xcode** içinde açıp `Cmd + R` ile çalıştırabilirsiniz.

## Lisans

Bu proje [MIT Lisansı](./LICENSE) altında lisanslanmıştır.
