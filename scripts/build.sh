#!/bin/zsh
# Builds Lueur.app (release) with its icon. Usage: scripts/build.sh
set -euo pipefail
cd "${0:A:h}/.."
# Universal: Apple silicon and Intel, glued with lipo.
swift build -c release --triple arm64-apple-macosx15.0
swift build -c release --triple x86_64-apple-macosx15.0
mkdir -p build
BIN=build/Lueur-universal
lipo -create .build/arm64-apple-macosx/release/Lueur .build/x86_64-apple-macosx/release/Lueur -output "$BIN"
"$BIN" --selftest

# Icon: rendered by the app itself, from the same lamp, beam and rail.
ICONSET=build/Lueur.iconset
rm -rf "$ICONSET" && mkdir -p "$ICONSET"
"$BIN" --icon build/icon-1024.png >/dev/null
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon-1024.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon-1024.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o build/Lueur.icns

APP=build/Lueur.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/fr.lproj"
cp "$BIN" "$APP/Contents/MacOS/Lueur"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp build/Lueur.icns "$APP/Contents/Resources/Lueur.icns"
codesign --force --sign - "$APP" >/dev/null 2>&1
# The download for the landing page.
rm -f site/Lueur.zip && ditto -c -k --keepParent "$APP" site/Lueur.zip
echo "$PWD/$APP"
