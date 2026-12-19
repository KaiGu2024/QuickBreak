#!/bin/zsh
# Builds dist/DeskGuard.app and dist/DeskGuard-<version>.dmg (Apple silicon + Intel).
# Needs only the Xcode Command Line Tools: xcode-select --install
set -e
cd "$(dirname "$0")"
VERSION=0.1.0
BUNDLE_ID=io.github.poliscinotdatasci.deskguard
SDK="$(xcrun --show-sdk-path)"
APP=dist/DeskGuard.app
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" dist/tmp

for arch in arm64 x86_64; do
  swiftc -O -target $arch-apple-macos11.0 -sdk "$SDK" Sources/*.swift -o dist/tmp/DeskGuard-$arch
done
lipo -create dist/tmp/DeskGuard-arm64 dist/tmp/DeskGuard-x86_64 -output "$APP/Contents/MacOS/DeskGuard"

swiftc -sdk "$SDK" scripts/icon.swift -o dist/tmp/icon
dist/tmp/icon dist/tmp/AppIcon.iconset
iconutil -c icns dist/tmp/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
cp Resources/rules.json "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>DeskGuard</string>
  <key>CFBundleExecutable</key><string>DeskGuard</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleDevelopmentRegion</key><string>zh_CN</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>读取浏览器当前标签页的网站域名，用来区分工作网站和视频网站。只记域名，不记完整网址。</string>
  <key>NSCameraUsageDescription</key><string>休息时用摄像头确认你做了起身动作。画面只在本机处理，不保存。</string>
</dict></plist>
PLIST
codesign --force --sign - "$APP"

# The disk image: drag the app onto the Applications link.
mkdir dist/tmp/dmg
cp -R "$APP" dist/tmp/dmg/
ln -s /Applications dist/tmp/dmg/Applications
cp Resources/first-open.txt "dist/tmp/dmg/第一次打开请看这里.txt"
hdiutil create -quiet -volname DeskGuard -srcfolder dist/tmp/dmg -format UDZO -ov "dist/DeskGuard-$VERSION.dmg"
rm -rf dist/tmp
echo "built dist/DeskGuard-$VERSION.dmg"
