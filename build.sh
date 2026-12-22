#!/bin/zsh
set -e
cd "$(dirname "$0")"
APP=~/Applications/Jasność\ monitora.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
swiftc -O main.swift ramka.swift -F /System/Library/PrivateFrameworks -framework DisplayServices -o "$APP/Contents/MacOS/JasnoscMonitora"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>JasnoscMonitora</string>
<key>CFBundleIdentifier</key><string>io.github.hruszka.jasnoscmonitora</string>
<key>CFBundleName</key><string>Jasność monitora</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>12.0</string>
</dict></plist>
P
codesign --force --sign - -r='designated => identifier "io.github.hruszka.jasnoscmonitora"' "$APP"
echo "OK: $APP"
