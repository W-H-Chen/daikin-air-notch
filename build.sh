#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="Daikin Air.app"
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/$APP_NAME"
MACOS_DIR="$APP_DIR/Contents/MacOS"
EXECUTABLE="$MACOS_DIR/DaikinAir"

ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macosx13.0"

echo "Building Daikin Air ($TARGET)..."
rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR"

swiftc \
  -parse-as-library \
  -O \
  -target "$TARGET" \
  -lsqlite3 \
  "$ROOT_DIR"/Sources/DaikinAir/*.swift \
  -o "$EXECUTABLE"

cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
codesign --force --sign - "$APP_DIR"

echo "Built: $APP_DIR"
echo "Run with: open \"$APP_DIR\""
