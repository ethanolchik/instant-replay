#!/bin/bash
# Builds build/InstantReplay.app. Set SIGN_IDENTITY to sign with a certificate instead of ad hoc.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
bin="$(swift build -c release --show-bin-path)"
app="build/InstantReplay.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp "$bin/InstantReplay" "$app/Contents/MacOS/"
cp "$bin/replay" "$app/Contents/Helpers/"

if [ ! -f build/AppIcon.icns ] || [ scripts/make-icon.swift -nt build/AppIcon.icns ]; then
  swift scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$app/Contents/Resources/"

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>io.github.ethanolchik.instant-replay</string>
  <key>CFBundleName</key><string>Instant Replay</string>
  <key>CFBundleDisplayName</key><string>Instant Replay</string>
  <key>CFBundleExecutable</key><string>InstantReplay</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>So a replay can be sent to the coding agent running in your terminal.</string>
  <key>NSMicrophoneUsageDescription</key><string>So you can say what went wrong instead of typing it. Speech is turned into text on your Mac.</string>
</dict>
</plist>
PLIST

identity="${SIGN_IDENTITY:--}"
codesign --force --options runtime --sign "$identity" "$app/Contents/Helpers/replay"
codesign --force --options runtime --entitlements scripts/InstantReplay.entitlements --sign "$identity" "$app"
echo "Built $app"
