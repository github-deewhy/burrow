#!/bin/bash
# Builds Burrow.app (release, native arch, ad-hoc signed).
set -euo pipefail
cd "$(dirname "$0")"

APP="Burrow.app"
VERSION="$(tr -d '[:space:]' < VERSION)"          # single source of truth (SemVer)
BUILD="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
swift build -c release
BIN="$(swift build -c release --show-bin-path)/Burrow"

# App icon (generated from tools/make_icon.swift when missing)
[ -f Resources/AppIcon.icns ] || swift tools/make_icon.swift "$(pwd)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Burrow"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
install -m 0755 helper/burrow-helper "$APP/Contents/Resources/burrow-helper"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Burrow</string>
  <key>CFBundleDisplayName</key><string>Burrow</string>
  <key>CFBundleIdentifier</key><string>com.burrow.app</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>Burrow</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc signature with a FIXED designated requirement (bundle id only), so the Keychain access you grant
# (Always Allow) survives rebuilds. The default ad-hoc requirement is the binary hash, which changes every build.
codesign --force --sign - --identifier com.burrow.app -r='designated => identifier "com.burrow.app"' "$APP" >/dev/null
echo "Built $(pwd)/$APP (v$VERSION, build $BUILD)"
