#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC_FILE="$PROJECT_ROOT/swift/MouseScrollReverser.swift"

INSTALL_DIR="${INSTALL_DIR:-$HOME/Library/Application Support/raycast-reverse-mouse-direction}"
APP_NAME="MouseScrollReverser.app"
BIN_NAME="MouseScrollReverser"
BUNDLE_ID="com.local.raycast-reverse-mouse-direction.daemon"
APP_PATH="$INSTALL_DIR/$APP_NAME"
TMP_APP_PATH="$INSTALL_DIR/.${APP_NAME}.tmp.$$"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "Error: swiftc not found. Please install Xcode Command Line Tools: xcode-select --install" >&2
  exit 1
fi

mkdir -p "$INSTALL_DIR"
trap 'rm -rf "$TMP_APP_PATH"' EXIT

mkdir -p "$TMP_APP_PATH/Contents/MacOS"

cat > "$TMP_APP_PATH/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>${BIN_NAME}</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>MouseScrollReverser</string>
  <key>CFBundleDisplayName</key>
  <string>MouseScrollReverser</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
EOF

echo "Compiling $SRC_FILE..."
swiftc -O \
  -framework CoreGraphics \
  -framework ApplicationServices \
  "$SRC_FILE" \
  -o "$TMP_APP_PATH/Contents/MacOS/$BIN_NAME"

chmod 755 "$TMP_APP_PATH/Contents/MacOS/$BIN_NAME"

SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
echo "Signing app bundle with identity: $SIGN_IDENTITY"
codesign --force --deep --sign "$SIGN_IDENTITY" "$TMP_APP_PATH"

rm -rf "$APP_PATH"
mv "$TMP_APP_PATH" "$APP_PATH"
# Clean up legacy bare binary if it exists
rm -f "$INSTALL_DIR/mouse-scroll-reverser"

echo "Installed daemon app bundle to: $APP_PATH"
