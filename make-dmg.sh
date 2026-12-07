#!/bin/zsh
# Builds PhoneShare.app and packages it as dist/PhoneShare.dmg (drag-to-Applications installer).
set -e
cd "$(dirname "$0")"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)
STAGE=$(mktemp -d)
APP="$STAGE/PhoneShare.app" ./build.sh
ln -s /Applications "$STAGE/Applications"
mkdir -p dist
rm -f "dist/PhoneShare-$VERSION.dmg"
hdiutil create -volname "PhoneShare" -srcfolder "$STAGE" -ov -format UDZO "dist/PhoneShare-$VERSION.dmg" >/dev/null
rm -rf "$STAGE"
echo "Created dist/PhoneShare-$VERSION.dmg"
