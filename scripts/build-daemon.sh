#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC_FILE="$PROJECT_ROOT/swift/MouseScrollReverser.swift"

INSTALL_DIR="${INSTALL_DIR:-$HOME/Library/Application Support/raycast-reverse-mouse-direction}"
BIN_NAME="mouse-scroll-reverser"
BIN_PATH="$INSTALL_DIR/$BIN_NAME"
TMP_PATH="$INSTALL_DIR/.${BIN_NAME}.tmp.$$"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "Error: swiftc not found. Please install Xcode Command Line Tools: xcode-select --install" >&2
  exit 1
fi

mkdir -p "$INSTALL_DIR"
trap 'rm -f "$TMP_PATH"' EXIT

echo "Compiling $SRC_FILE..."
swiftc -O \
  -framework CoreGraphics \
  -framework ApplicationServices \
  "$SRC_FILE" \
  -o "$TMP_PATH"

SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
echo "Signing binary with identity: $SIGN_IDENTITY"
codesign --force --sign "$SIGN_IDENTITY" "$TMP_PATH"

chmod 755 "$TMP_PATH"
mv -f "$TMP_PATH" "$BIN_PATH"

echo "Installed daemon binary to: $BIN_PATH"
