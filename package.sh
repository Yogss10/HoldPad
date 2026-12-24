#!/bin/sh
# Builds HoldPad and packs it into HoldPad-<version>.dmg with a shortcut to Applications.
set -e
cd "$(dirname "$0")"
./build.sh
version=$(plutil -extract CFBundleShortVersionString raw HoldPad.app/Contents/Info.plist)
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
cp -R HoldPad.app "$folder/"
ln -s /Applications "$folder/Applications"
hdiutil create -volname HoldPad -srcfolder "$folder" -format UDZO -ov -quiet "HoldPad-$version.dmg"
echo "HoldPad-$version.dmg"
shasum -a 256 "HoldPad-$version.dmg"
