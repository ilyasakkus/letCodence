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

# Match minimum deployment target macOS 14.0 (Sonoma)
export MACOSX_DEPLOYMENT_TARGET="14.0"
# Ensure ~/.cargo/bin is available when invoked from Xcode or GUI shells
export PATH="$HOME/.cargo/bin:$PATH"

if ! command -v cargo >/dev/null 2>&1; then
    echo "Error: 'cargo' not found. Please install Rust via https://rustup.rs" >&2
    exit 1
fi

echo "==> [1/6] Preparing build directories..."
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
    echo "    Info: --host-only mode enabled (${TARGETS[0]})."
fi

if command -v rustup >/dev/null 2>&1; then
    INSTALLED_TARGETS="$(rustup target list --installed)"
    for TARGET in "${TARGETS[@]}"; do
        if ! grep -qx "$TARGET" <<<"$INSTALLED_TARGETS"; then
            echo "==> Installing missing Rust target: $TARGET"
            rustup target add "$TARGET"
        fi
    done
fi

echo "==> [2/6] Building letcodence-core (Release, macOS $MACOSX_DEPLOYMENT_TARGET)..."
STATIC_LIBS=()
for TARGET in "${TARGETS[@]}"; do
    echo "    -> Target: $TARGET"
    cargo build \
        --manifest-path "$CORE_DIR/Cargo.toml" \
        --lib \
        --release \
        --target "$TARGET"
    STATIC_LIBS+=("$CORE_DIR/target/$TARGET/release/libletcodence_core.a")
done

echo "==> [3/6] Creating universal static archive via lipo..."
UNIVERSAL_LIB="$UNIVERSAL_DIR/libletcodence_core.a"
lipo -create "${STATIC_LIBS[@]}" -output "$UNIVERSAL_LIB"
lipo -info "$UNIVERSAL_LIB"

echo "==> [4/6] Generating Swift bindings (letcodence_core.swift) via UniFFI..."
PRIMARY_DYLIB="$CORE_DIR/target/${TARGETS[0]}/release/libletcodence_core.dylib"
(
    cd "$CORE_DIR"
    cargo run \
        --bin uniffi-bindgen -- \
        generate \
        --library "$PRIMARY_DYLIB" \
        --language swift \
        --no-format \
        --out-dir "$GEN_DIR"
)

echo "==> [5/6] Packaging Clang modulemap and XCFramework..."
cp "$GEN_DIR/letcodence_coreFFI.h" "$HEADERS_DIR/letcodence_coreFFI.h"
# SwiftPM / Clang C module discovery requires `module.modulemap`
cp "$GEN_DIR/letcodence_coreFFI.modulemap" "$HEADERS_DIR/module.modulemap"

rm -rf "$XCFRAMEWORK_OUT"
xcodebuild -create-xcframework \
    -library "$UNIVERSAL_LIB" \
    -headers "$HEADERS_DIR" \
    -output "$XCFRAMEWORK_OUT"

echo "==> [6/6] Copying generated Swift bindings into macOS package..."
cp "$GEN_DIR/letcodence_core.swift" "$SWIFT_BINDINGS_DIR/letcodence_core.swift"

echo ""
echo "Done! Generated artifacts:"
echo "  - XCFramework : $XCFRAMEWORK_OUT"
echo "  - Swift FFI   : $SWIFT_BINDINGS_DIR/letcodence_core.swift"
