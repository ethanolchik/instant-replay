#!/bin/bash
# Builds build/InstantReplay.app. Set SIGN_IDENTITY to sign with a certificate instead of ad hoc, and VERSION for releases.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
bin="$(swift build -c release --show-bin-path)"
app="build/InstantReplay.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp "$bin/InstantReplay" "$app/Contents/MacOS/"
cp "$bin/replay" "$app/Contents/Helpers/"

# Compiles the layered icon, which also gives the dark, clear and tinted versions. Needs Xcode.
# The paths are absolute because actool's background helper resolves relative ones against the folder it first ran in.
log="$(xcrun actool "$PWD/scripts/AppIcon.icon" --compile "$PWD/$app/Contents/Resources" --app-icon AppIcon --platform macosx \
  --minimum-deployment-target 26.0 --output-partial-info-plist "$bin/AppIcon.plist" 2>&1)" || true
if [ ! -f "$app/Contents/Resources/Assets.car" ] || [ ! -f "$app/Contents/Resources/AppIcon.icns" ]; then
  echo "The icon wasn't built:" >&2
  echo "$log" >&2
  exit 1
fi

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
  <key>CFBundleIconName</key><string>AppIcon</string>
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

if [ -n "${VERSION:-}" ]; then
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$app/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "$VERSION" "$app/Contents/Info.plist"
fi

identity="${SIGN_IDENTITY:--}"
codesign --force --options runtime --sign "$identity" "$app/Contents/Helpers/replay"
codesign --force --options runtime --entitlements scripts/InstantReplay.entitlements --sign "$identity" "$app"
echo "Built $app"
