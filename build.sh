#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="Skylight.app"
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/$APP_NAME"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RESOURCES_DIR="$APP_DIR/Contents/Resources"
EXECUTABLE="$MACOS_DIR/Skylight"
MIN_MACOS="13.0"

echo "Building Skylight (Universal macOS ${MIN_MACOS}+ for 2020+ Intel & Apple Silicon Macs)..."
rm -rf "$APP_DIR" "$BUILD_DIR/Daikin Air.app"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

ARM_BIN="$BUILD_DIR/Skylight-arm64"
X86_BIN="$BUILD_DIR/Skylight-x86_64"
rm -f "$ARM_BIN" "$X86_BIN"

SWIFT_CACHE_DIR="${TMPDIR:-/tmp}/skylight-swift-module-cache"
mkdir -p "$SWIFT_CACHE_DIR"

swiftc \
  -module-cache-path "$SWIFT_CACHE_DIR" \
  -parse-as-library \
  -O \
  -target "arm64-apple-macosx${MIN_MACOS}" \
  -lsqlite3 \
  "$ROOT_DIR"/Sources/DaikinAir/*.swift \
  -o "$ARM_BIN"

if swiftc \
  -module-cache-path "$SWIFT_CACHE_DIR" \
  -parse-as-library \
  -O \
  -target "x86_64-apple-macosx${MIN_MACOS}" \
  -lsqlite3 \
  "$ROOT_DIR"/Sources/DaikinAir/*.swift \
  -o "$X86_BIN" 2>/dev/null; then
  lipo -create -output "$EXECUTABLE" "$ARM_BIN" "$X86_BIN"
  rm -f "$ARM_BIN" "$X86_BIN"
  echo "Created Universal Binary (arm64 + x86_64, macOS ${MIN_MACOS}+)."
else
  mv "$ARM_BIN" "$EXECUTABLE"
  rm -f "$X86_BIN"
  echo "Created arm64 Binary (macOS ${MIN_MACOS}+)."
fi

cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
cp "$ROOT_DIR/Resources/AppIcon-warm.png" "$RESOURCES_DIR/AppIcon-warm.png"
cp "$ROOT_DIR/Resources/AppIcon-aurora.png" "$RESOURCES_DIR/AppIcon-aurora.png"
codesign --force --sign - "$APP_DIR"

echo "Built: $APP_DIR"
echo "Run with: open \"$APP_DIR\""
