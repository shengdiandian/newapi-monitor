#!/bin/bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP="$HOME/Desktop/NewAPI Monitor.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -target arm64-apple-macosx13.0 -framework Cocoa "$DIR/main.swift" -o "$DIR/build/arm64"
swiftc -O -target x86_64-apple-macosx13.0 -framework Cocoa "$DIR/main.swift" -o "$DIR/build/x86_64"
lipo -create "$DIR/build/arm64" "$DIR/build/x86_64" -output "$APP/Contents/MacOS/NewAPIMonitor"
cp "$DIR/assets/icon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$DIR/assets/icon.png" "$APP/Contents/Resources/icon.png"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>NewAPI Monitor</string>
  <key>CFBundleDisplayName</key><string>NewAPI Monitor</string>
  <key>CFBundleIdentifier</key><string>local.newapi.monitor</string>
  <key>CFBundleExecutable</key><string>NewAPIMonitor</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1.0</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
echo "已生成：$APP"
