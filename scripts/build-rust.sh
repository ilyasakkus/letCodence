#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# LetCodence - Rust Core -> Universal macOS XCFramework & UniFFI Swift Builder
# ==============================================================================

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CORE_DIR="$ROOT_DIR/core"
MACOS_DIR="$ROOT_DIR/macos"

BUILD_TEMP_DIR="$CORE_DIR/target/uniffi-xcframework"
GEN_DIR="$BUILD_TEMP_DIR/generated"
HEADERS_DIR="$BUILD_TEMP_DIR/headers"
UNIVERSAL_DIR="$BUILD_TEMP_DIR/universal"

XCFRAMEWORK_OUT="$MACOS_DIR/Frameworks/letcodence_coreFFI.xcframework"
SWIFT_BINDINGS_DIR="$MACOS_DIR/Sources/LetCodenceCore"

# Minimum hedef macOS 14.0 (Sonoma) — linker sürüm uyarılarını önler
export MACOSX_DEPLOYMENT_TARGET="14.0"
# Xcode veya GUI ortamlarından çalıştırıldığında ~/.cargo/bin dizinini PATH'e ekle
export PATH="$HOME/.cargo/bin:$PATH"

if ! command -v cargo >/dev/null 2>&1; then
    echo "Hata: 'cargo' bulunamadı. Lütfen https://rustup.rs adresinden Rust kurulumunu tamamlayın." >&2
    exit 1
fi

echo "==> [1/6] Derleme dizinleri hazırlanıyor..."
rm -rf "$BUILD_TEMP_DIR"
mkdir -p "$GEN_DIR" "$HEADERS_DIR" "$UNIVERSAL_DIR" "$MACOS_DIR/Frameworks" "$SWIFT_BINDINGS_DIR"

TARGETS=("aarch64-apple-darwin" "x86_64-apple-darwin")

if [[ "${1:-}" == "--host-only" ]]; then
    HOST_ARCH="$(uname -m)"
    if [[ "$HOST_ARCH" == "arm64" ]]; then
        TARGETS=("aarch64-apple-darwin")
    else
        TARGETS=("x86_64-apple-darwin")
    fi
    echo "    Bilgi: --host-only modu aktif (${TARGETS[0]})."
fi

if command -v rustup >/dev/null 2>&1; then
    INSTALLED_TARGETS="$(rustup target list --installed)"
    for TARGET in "${TARGETS[@]}"; do
        if ! grep -qx "$TARGET" <<<"$INSTALLED_TARGETS"; then
            echo "==> Eksik Rust hedefi kuruluyor: $TARGET"
            rustup target add "$TARGET"
        fi
    done
fi

echo "==> [2/6] letcodence-core derleniyor (Release, macOS $MACOSX_DEPLOYMENT_TARGET)..."
STATIC_LIBS=()
for TARGET in "${TARGETS[@]}"; do
    echo "    -> Hedef: $TARGET"
    cargo build \
        --manifest-path "$CORE_DIR/Cargo.toml" \
        --lib \
        --release \
        --target "$TARGET"
    STATIC_LIBS+=("$CORE_DIR/target/$TARGET/release/libletcodence_core.a")
done

echo "==> [3/6] lipo ile statik kütüphane birleştiriliyor..."
UNIVERSAL_LIB="$UNIVERSAL_DIR/libletcodence_core.a"
lipo -create "${STATIC_LIBS[@]}" -output "$UNIVERSAL_LIB"
lipo -info "$UNIVERSAL_LIB"

echo "==> [4/6] UniFFI üzerinden Swift bağlamaları (letcodence_core.swift) üretiliyor..."
PRIMARY_DYLIB="$CORE_DIR/target/${TARGETS[0]}/release/libletcodence_core.dylib"
cargo run \
    --manifest-path "$CORE_DIR/Cargo.toml" \
    --bin uniffi-bindgen -- \
    generate \
    --library "$PRIMARY_DYLIB" \
    --language swift \
    --out-dir "$GEN_DIR"

echo "==> [5/6] Clang modulemap ve XCFramework oluşturuluyor..."
cp "$GEN_DIR/letcodence_coreFFI.h" "$HEADERS_DIR/letcodence_coreFFI.h"
# Xcode / SwiftPM C modül keşfi için dosya adı `module.modulemap` olmalıdır
cp "$GEN_DIR/letcodence_coreFFI.modulemap" "$HEADERS_DIR/module.modulemap"

rm -rf "$XCFRAMEWORK_OUT"
xcodebuild -create-xcframework \
    -library "$UNIVERSAL_LIB" \
    -headers "$HEADERS_DIR" \
    -output "$XCFRAMEWORK_OUT"

echo "==> [6/6] Swift binding dosyası macOS projesine kopyalanıyor..."
cp "$GEN_DIR/letcodence_core.swift" "$SWIFT_BINDINGS_DIR/letcodence_core.swift"

echo ""
echo "Basarili! Uretilen dosyalar:"
echo "  - XCFramework : $XCFRAMEWORK_OUT"
echo "  - Swift FFI   : $SWIFT_BINDINGS_DIR/letcodence_core.swift"
