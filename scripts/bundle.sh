#!/bin/sh
# Build a release mStat.app in build/ (menu bar only app, ad-hoc signed).
set -e
cd "$(dirname "$0")/.."
swift build -c release --product mStat
APP=build/mStat.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/mStat" "$APP/Contents/MacOS/mStat"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>mStat</string>
  <key>CFBundleDisplayName</key><string>mStat</string>
  <key>CFBundleIdentifier</key><string>local.mstat.menu</string>
  <key>CFBundleExecutable</key><string>mStat</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocationWhenInUseUsageDescription</key><string>Afficher le nom du réseau Wi-Fi.</string>
  <key>NSLocationUsageDescription</key><string>Afficher le nom du réseau Wi-Fi.</string>
</dict>
</plist>
PLIST
codesign --force --sign - "$APP"
echo "Built $APP"
