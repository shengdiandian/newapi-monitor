#!/bin/bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
MIN_MACOS=12.0
VERSION=1.1.0
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/stage/NewAPI Monitor.app"
DMG="$DIR/dist/NewAPI-Monitor-${VERSION}-macOS-${MIN_MACOS}-universal.dmg"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$DIR/dist"

swiftc -O -target "arm64-apple-macosx$MIN_MACOS" -framework Cocoa "$DIR/main.swift" -o "$WORK/arm64"
# 新版 Apple 工具链不含 Intel 兼容库；当前未使用 Swift 并发任务或参数包。
swiftc -O -target "x86_64-apple-macosx$MIN_MACOS" -runtime-compatibility-version none \
  -framework Cocoa "$DIR/main.swift" -o "$WORK/x86_64"
lipo -create "$WORK/arm64" "$WORK/x86_64" -output "$APP/Contents/MacOS/NewAPIMonitor"
cp "$DIR/assets/icon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$DIR/assets/icon.png" "$APP/Contents/Resources/icon.png"
cp "$DIR/LICENSE" "$APP/Contents/Resources/LICENSE"

cat > "$APP/Contents/Info.plist" <<PLIST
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
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_MACOS</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
codesign --verify --strict --all-architectures "$APP"
ln -s /Applications "$WORK/stage/Applications"
hdiutil create -volname "NewAPI Monitor" -srcfolder "$WORK/stage" -format UDZO -fs HFS+ "$WORK/monitor.dmg"
mv "$WORK/monitor.dmg" "$DMG"
echo "已生成：$DMG"
