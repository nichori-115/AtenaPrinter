#!/bin/bash
# Builds AtenaPrinter.app (works with Command Line Tools only; no Xcode needed)
set -e
cd "$(dirname "$0")"
APP=build/AtenaPrinter.app
mkdir -p "$APP/Contents/MacOS"
swiftc -O ${SWIFT_FLAGS:-} -parse-as-library -target arm64-apple-macosx14.0 Sources/AtenaPrinter/*.swift -o "$APP/Contents/MacOS/AtenaPrinter"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>宛名印刷</string>
<key>CFBundleIdentifier</key><string>local.atenaprinter</string>
<key>CFBundleExecutable</key><string>AtenaPrinter</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSContactsUsageDescription</key><string>宛名印刷に使う住所を連絡先から取り込みます。</string>
</dict></plist>
P
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $APP"
