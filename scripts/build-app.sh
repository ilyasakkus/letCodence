#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# LetCodence - Native macOS .app Bundle & DMG Packager (arm64 / x86_64)
# ==============================================================================

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MACOS_DIR="$ROOT_DIR/macos"
DIST_DIR="$ROOT_DIR/build"

ARCH="${1:-$(uname -m)}"
if [[ "$ARCH" != "arm64" && "$ARCH" != "x86_64" ]]; then
    echo "Usage: $0 [arm64|x86_64]" >&2
    exit 1
fi

APP_NAME="LetCodence"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
DMG_PATH="$DIST_DIR/${APP_NAME}-macos-${ARCH}.dmg"

if [[ ! -d "$MACOS_DIR/Frameworks/letcodence_coreFFI.xcframework" ]]; then
    echo "==> Rust XCFramework not found. Running scripts/build-rust.sh first..."
    "$ROOT_DIR/scripts/build-rust.sh"
fi

echo "==> [1/3] Compiling $APP_NAME (Release, arch: $ARCH)..."
swift build \
    --package-path "$MACOS_DIR" \
    --configuration release \
    --arch "$ARCH"

BIN_DIR="$(swift build --package-path "$MACOS_DIR" --configuration release --arch "$ARCH" --show-bin-path)"
BIN_PATH="$BIN_DIR/LetCodenceApp"

echo "==> [2/3] Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>dev.letcodence.ide</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <string>true</string>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

printf "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"

# Ad-hoc sign so macOS Gatekeeper runs local Apple Silicon binaries cleanly
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "==> [3/3] Creating distributable disk image ($DMG_PATH)..."
rm -f "$DMG_PATH"
hdiutil create \
    -volname "$APP_NAME" \
    -srcfolder "$APP_BUNDLE" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null

echo ""
echo "Success!"
echo "  - App Bundle : $APP_BUNDLE"
echo "  - Disk Image : $DMG_PATH"
