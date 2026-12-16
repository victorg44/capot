#!/bin/bash
# Compile Capot.app et l'installe dans ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"
APP=build/Capot.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
# Binaire universel (Intel + Apple Silicon)
for arch in x86_64 arm64; do
  swiftc -O main.swift -target "$arch-apple-macos13.0" -o "build/Capot-$arch" -framework Cocoa -framework IOKit
done
lipo -create build/Capot-x86_64 build/Capot-arm64 -output "$APP/Contents/MacOS/Capot"
rm -f build/Capot-x86_64 build/Capot-arm64
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Capot</string>
  <key>CFBundleIdentifier</key><string>local.capot</string>
  <key>CFBundleExecutable</key><string>Capot</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
EOF
codesign --force -s - "$APP"
rm -rf ~/Applications/Capot.app
cp -R "$APP" ~/Applications/
echo "Installé : ~/Applications/Capot.app"
