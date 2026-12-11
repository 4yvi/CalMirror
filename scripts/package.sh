#!/usr/bin/env bash
# Builds CalMirror.app (universal, ad-hoc signed) plus CalMirror-<version>.dmg and .zip into ./dist.
# Usage: scripts/package.sh [version]     (default: 0.1.0)
set -euo pipefail

VERSION="${1:-0.1.0}"
APP="CalMirror"
BUNDLE_ID="io.github.calmirror.CalMirror"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$ROOT/dist"
APP_DIR="$DIST/$APP.app"

cd "$ROOT"
rm -rf "$DIST"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/$APP"
cp "$BIN" "$APP_DIR/Contents/MacOS/$APP"

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$APP</string>
    <key>CFBundleDisplayName</key><string>$APP</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key><string>$APP</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSCalendarsUsageDescription</key>
    <string>CalMirror reads your calendars and creates mirror events between them.</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>CalMirror reads your calendars and creates mirror events between them.</string>
</dict>
</plist>
PLIST

# Ad-hoc signature: free, no Apple Developer ID. Gatekeeper still asks once (see README).
codesign --force --deep --sign - "$APP_DIR"

(cd "$DIST" && ditto -c -k --keepParent "$APP.app" "$APP-$VERSION.zip")

STAGING="$DIST/dmg"
mkdir -p "$STAGING"
cp -R "$APP_DIR" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "$APP" -srcfolder "$STAGING" -ov -format UDZO "$DIST/$APP-$VERSION.dmg" >/dev/null
rm -rf "$STAGING"

echo "Built:"
ls -1 "$DIST"
