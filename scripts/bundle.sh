#!/bin/zsh
# Builds build/Raraku.app and build/raraku (arm64, ad-hoc signed). Run from anywhere.
set -euo pipefail
cd "${0:A:h}/.."
app=build/Raraku.app
rm -rf "$app" build/raraku
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
# Apple silicon only: an x86_64 slice makes recent macOS warn that the app will stop working
swift build -c release --triple arm64-apple-macosx
bin=$(swift build -c release --triple arm64-apple-macosx --show-bin-path)
# the SwiftPM target is RarakuApp; the bundle executable is called Raraku
cp "$bin/RarakuApp" "$app/Contents/MacOS/Raraku"
cp "$bin/raraku" build/raraku
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>io.github.namewithin.raraku</string>
  <key>CFBundleName</key><string>Raraku</string>
  <key>CFBundleExecutable</key><string>Raraku</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>LSUIElement</key><true/>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
</dict>
</plist>
PLIST
# strip first: changing a binary after signing breaks the signature
strip -x "$app/Contents/MacOS/Raraku" build/raraku
codesign -s - --force build/raraku
codesign -s - --force "$app"
codesign -v "$app"
echo "built $app and build/raraku"
