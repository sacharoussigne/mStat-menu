#!/bin/sh
# Builds build/mStat.app (Apple Silicon, release, menu bar only app).
# Version from VERSION. Signed with "mStat Release Signing" when that certificate exists
# (scripts/signing-cert.sh), so macOS keeps granted permissions across updates; ad-hoc otherwise.
set -e
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
version="$(tr -d '[:space:]' < VERSION)"
build_number="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

# No path of this Mac in the binaries (#file strings, debug info).
for product in mStat mstat-fan-helper; do
  swift build -c release --product "$product" --arch arm64 \
    -Xswiftc -file-prefix-map -Xswiftc "$root=/mstat" \
    -Xswiftc -file-prefix-map -Xswiftc "$HOME=/home" \
    -Xcc "-ffile-prefix-map=$root=/mstat"
done
bin="$(swift build -c release --arch arm64 --show-bin-path)"

APP=build/mStat.app
rm -rf "$APP"
helper_label="io.github.sacharoussigne.mstat.helper"
helper="$APP/Contents/Library/LaunchServices/$helper_label"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Library/LaunchServices"
cp "$bin/mStat" "$APP/Contents/MacOS/mStat"
cp "$bin/mstat-fan-helper" "$helper"
strip -x "$APP/Contents/MacOS/mStat" "$helper"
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
  <key>NSMicrophoneUsageDescription</key><string>Mesurer le bruit des ventilateurs pendant l'étalonnage (rien n'est enregistré).</string>
</dict>
</plist>
PLIST
identity="mStat Release Signing"
sign="-"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "$identity"; then sign="$identity"; fi
# Inside-out: the helper first (it checks the app is signed by the same certificate), then the app.
codesign --force --sign "$sign" --identifier "$helper_label" "$helper"
codesign --force --sign "$sign" "$APP"
echo "Built $APP ($version)"
