#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
if [[ ! -d "$SDK" ]]; then SDK="$(xcrun --sdk macosx --show-sdk-path)"; fi
APP="$PWD/dist/SPYDER-X.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" .build-cache
swiftc -sdk "$SDK" -module-cache-path "$PWD/.build-cache" -target arm64-apple-macosx13.0 -O main.swift BrowserMenu.swift Downloads.swift -o "$APP/Contents/MacOS/SpiderX" -framework AppKit -framework WebKit
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SpiderX</string>
<key>CFBundleIdentifier</key><string>local.spiderx.browser</string>
<key>CFBundleName</key><string>SPYDER-X</string>
<key>CFBundleDisplayName</key><string>SPYDER-X</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.6</string>
<key>CFBundleVersion</key><string>7</string>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLName</key><string>SPYDER-X web URLs</string>
<key>CFBundleTypeRole</key><string>Viewer</string>
<key>CFBundleURLSchemes</key><array><string>http</string><string>https</string></array>
</dict></array>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>CFBundleIconFile</key><string>SpiderX</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
if [[ ! -f "$APP/Contents/Resources/SpiderX.icns" ]]; then
  swift -sdk "$SDK" -module-cache-path "$PWD/.build-cache" icon.swift "$PWD/.build-cache/SpiderX.iconset"
  python3 make_icns.py "$PWD/.build-cache/SpiderX.iconset" "$APP/Contents/Resources/SpiderX.icns"
fi
cp StartLogo.png "$APP/Contents/Resources/StartLogo.png"
codesign --force --sign - "$APP"
if [[ "${1:-}" == "--app-only" ]]; then exit 0; fi
STAGE="$PWD/.build-cache/installer-spyder-x"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/SPYDER-X.app"
ln -sfn /Applications "$STAGE/Applications"
hdiutil create -volname "SPYDER-X" -srcfolder "$STAGE" -ov -format UDZO "dist/SPYDER-X.dmg"
