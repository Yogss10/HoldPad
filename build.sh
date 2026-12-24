#!/bin/sh
# Builds HoldPad.app next to this script, for Apple silicon and Intel, and runs its self-check.
set -e
cd "$(dirname "$0")"
app=HoldPad.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp HoldPad.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>HoldPad</string>
<key>CFBundleIconFile</key><string>HoldPad</string>
<key>CFBundleIdentifier</key><string>local.holdpad</string>
<key>CFBundleName</key><string>HoldPad</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.3</string>
<key>CFBundleVersion</key><string>4</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P

parts=$(mktemp -d)
trap 'rm -rf "$parts"' EXIT
compile() { xcrun swiftc -O -swift-version 5 -target "$1-apple-macos14.0" *.swift -o "$parts/$1"; }
compile x86_64 &
compile arm64
wait $! # stops here if the Intel build failed
lipo -create "$parts/arm64" "$parts/x86_64" -output "$app/Contents/MacOS/HoldPad"

# A certificate of your own keeps HoldPad's Accessibility permission across rebuilds. Without one
# (in a fresh clone, say) the app still works, but macOS asks for the permission after each build.
identity="HoldPad Signing"
if ! security find-certificate -c "$identity" >/dev/null 2>&1; then
  echo "note: no \"$identity\" certificate, so macOS will ask for the permission again"
  identity=-
fi
codesign --force --sign "$identity" "$app"

# The trackpad framework prints a line per start, so show only the result unless something fails.
if result=$("$app/Contents/MacOS/HoldPad" --check preview.png 2>&1); then
  echo "$result" | tail -1
else
  echo "$result"
  exit 1
fi
