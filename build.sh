#!/bin/zsh
# Builds SaysWho.app with just the Xcode Command Line Tools (a full Xcode is not required).
#   ./build.sh            build into build/SaysWho.app
#   ./build.sh --install  also copy it to /Applications
set -euo pipefail
cd "${0:A:h}"
APP="build/SaysWho.app"
rm -rf "$APP" build/icon.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "▸ Tests"
swiftc -swift-version 5 -O Sources/Core/*.swift Tests/main.swift -o build/coretests
build/coretests build >/dev/null && echo "  passed"

echo "▸ Localizations"
python3 scripts/check-localizations.py | sed 's/^/  /'

echo "▸ Compiling"
swiftc -swift-version 5 -O -target arm64-apple-macos13.0 -parse-as-library \
  Sources/Core/*.swift Sources/App/*.swift -o "$APP/Contents/MacOS/SaysWho"

echo "▸ Icon"
swiftc -O Resources/make_icon.swift -o build/make_icon
build/make_icon build/icon.iconset
iconutil -c icns build/icon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cp Resources/Info.plist "$APP/Contents/Info.plist"
# The version is set in one place: CFBundleShortVersionString in Resources/Info.plist.
VERSION=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
plutil -replace CFBundleVersion -string "$VERSION" "$APP/Contents/Info.plist"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "▸ Built: $APP ($VERSION)"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/SaysWho.app
  cp -R "$APP" /Applications/
  echo "▸ Installed: /Applications/SaysWho.app"
fi
