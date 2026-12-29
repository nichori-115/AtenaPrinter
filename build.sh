#!/bin/bash
# Builds AtenaPrinter.app (works with Command Line Tools only; no Xcode needed)
# Usage:
#   ./build.sh           # arm64 build -> build/AtenaPrinter.app
#   UNIVERSAL=1 ./build.sh  # Universal (arm64 + x86_64) build
#   ./build.sh --dmg     # Universal build + build/AtenaPrinter.dmg
# Signing: uses the maintainer's self-signed certificate when it is in the keychain, so macOS
# treats updates as the same app and keeps its permissions. Without it, local builds are ad hoc
# signed. --dmg stops instead; set SIGN_IDENTITY=- to make an ad hoc DMG on purpose.
set -e
cd "$(dirname "$0")"
APP=build/AtenaPrinter.app
MAKE_DMG=0
if [ "${1:-}" = "--dmg" ]; then
    MAKE_DMG=1
    UNIVERSAL=1
fi

# SHA-1 of the public certificate "AtenaPrinter Local Signing" (not a secret).
RELEASE_IDENTITY=526FAB4E07D773385A048A750F58AC22BF63E332
if [ -z "${SIGN_IDENTITY:-}" ]; then
    # No -v: a self-signed certificate is never listed as trusted, but it can still sign.
    if security find-identity -p codesigning | grep -q "$RELEASE_IDENTITY"; then
        SIGN_IDENTITY=$RELEASE_IDENTITY
    elif [ "$MAKE_DMG" = "1" ]; then
        echo "Signing certificate not found. Import it, or set SIGN_IDENTITY=- for an ad hoc DMG." >&2
        exit 1
    else
        SIGN_IDENTITY=-
    fi
fi

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

if [ "${UNIVERSAL:-0}" = "1" ]; then
    TMP_ARCH=$(mktemp -d)
    trap 'rm -rf "$TMP_ARCH"' EXIT
    swiftc -O ${SWIFT_FLAGS:-} -parse-as-library -target arm64-apple-macosx14.0 Sources/AtenaPrinter/*.swift -o "$TMP_ARCH/AtenaPrinter_arm64"
    swiftc -O ${SWIFT_FLAGS:-} -parse-as-library -target x86_64-apple-macosx14.0 Sources/AtenaPrinter/*.swift -o "$TMP_ARCH/AtenaPrinter_x86_64"
    lipo -create "$TMP_ARCH/AtenaPrinter_arm64" "$TMP_ARCH/AtenaPrinter_x86_64" -output "$APP/Contents/MacOS/AtenaPrinter"
else
    swiftc -O ${SWIFT_FLAGS:-} -parse-as-library -target arm64-apple-macosx14.0 Sources/AtenaPrinter/*.swift -o "$APP/Contents/MacOS/AtenaPrinter"
fi

cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>宛名印刷</string>
<key>CFBundleIdentifier</key><string>local.atenaprinter</string>
<key>CFBundleExecutable</key><string>AtenaPrinter</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSContactsUsageDescription</key><string>宛名印刷に使う住所を連絡先から取り込みます。</string>
</dict></plist>
P
touch "$APP"
codesign --force --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --strict --all-architectures "$APP"
echo "Built $APP"

if [ "$MAKE_DMG" = "1" ]; then
    STAGE=$(mktemp -d)
    trap 'rm -rf "$TMP_ARCH" "$STAGE"' EXIT
    ditto "$APP" "$STAGE/AtenaPrinter.app"
    ln -s /Applications "$STAGE/Applications"
    hdiutil create -volname "宛名印刷" -srcfolder "$STAGE" -ov -format UDZO build/AtenaPrinter.dmg
    codesign --force --sign "$SIGN_IDENTITY" --identifier local.atenaprinter.dmg build/AtenaPrinter.dmg
    codesign --verify build/AtenaPrinter.dmg
    echo "Built build/AtenaPrinter.dmg"
fi
