#!/bin/zsh
# Builds PhoneShare.app (universal: Apple silicon + Intel).
# Default: installs to ~/Applications. Set APP=/path/PhoneShare.app to build elsewhere.
set -e
cd "$(dirname "$0")"
APP="${APP:-$HOME/Applications/PhoneShare.app}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
TMP=$(mktemp -d)
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target $arch-apple-macos13 main.swift -o "$TMP/PhoneShare-$arch"
done
lipo -create "$TMP/PhoneShare-arm64" "$TMP/PhoneShare-x86_64" -output "$APP/Contents/MacOS/PhoneShare"
rm -rf "$TMP"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"
echo "Built $APP"
