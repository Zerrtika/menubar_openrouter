#!/usr/bin/env bash
# Build a minimal menu-bar-only .app bundle from main.swift (macOS 13+).
set -euo pipefail

APP_NAME="OpenRouterCredits"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DIST="$ROOT/dist"
APP="$DIST/$APP_NAME.app"
CONTENTS="$APP/Contents"
MACOS_DIR="$CONTENTS/MacOS"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "swiftc not found. Install the Xcode command line tools first:" >&2
  echo "  xcode-select --install" >&2
  exit 1
fi

echo "Building $APP_NAME.app ..."
rm -rf "$APP"
mkdir -p "$MACOS_DIR"

# -parse-as-library is required because @main lives in a file named main.swift.
swiftc -O -swift-version 5 -parse-as-library \
  -framework SwiftUI -framework AppKit -framework Security \
  "$ROOT/main.swift" -o "$MACOS_DIR/$APP_NAME"

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>OpenRouterCredits</string>
    <key>CFBundleIdentifier</key>
    <string>com.zerrtika.openrouter-credits</string>
    <key>CFBundleName</key>
    <string>OpenRouter Credits</string>
    <key>CFBundleDisplayName</key>
    <string>OpenRouter Credits</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
PLIST

echo "Built: $APP"
echo "Open it with: open \"$APP\""
echo "If macOS blocks the app, right-click it and choose Open."
