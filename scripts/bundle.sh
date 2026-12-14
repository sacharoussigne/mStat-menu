#!/bin/sh
# Builds build/mStat.app (Apple Silicon, release, menu bar only app).
# Version from VERSION. Signed with "mStat Release Signing" when that certificate exists
# (scripts/signing-cert.sh), so macOS keeps granted permissions across updates; ad-hoc otherwise.
set -e
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
version="$(tr -d '[:space:]' < VERSION)"
build_number="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

# No path of this Mac in the binary (#file strings, debug info).
swift build -c release --product mStat --arch arm64 \
  -Xswiftc -file-prefix-map -Xswiftc "$root=/mstat" \
  -Xswiftc -file-prefix-map -Xswiftc "$HOME=/home" \
  -Xcc "-ffile-prefix-map=$root=/mstat"

APP=build/mStat.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --arch arm64 --show-bin-path)/mStat" "$APP/Contents/MacOS/mStat"
strip -x "$APP/Contents/MacOS/mStat"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>mStat</string>
  <key>CFBundleDisplayName</key><string>mStat</string>
  <key>CFBundleIdentifier</key><string>io.github.sacharoussigne.mstat</string>
  <key>CFBundleExecutable</key><string>mStat</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$build_number</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License · github.com/sacharoussigne/mStat-menu</string>
  <key>NSLocationWhenInUseUsageDescription</key><string>Afficher le nom du réseau Wi-Fi.</string>
  <key>NSLocationUsageDescription</key><string>Afficher le nom du réseau Wi-Fi.</string>
</dict>
</plist>
PLIST
identity="mStat Release Signing"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$identity"; then
  codesign --force --sign "$identity" "$APP"
else
  codesign --force --sign - "$APP"
fi
echo "Built $APP ($version)"
