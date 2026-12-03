#!/bin/zsh
# Builds Lueur for Windows (x64) from this Mac: build/windows/Lueur-win32-x64 and site/Lueur-Windows.zip.
# The zip is too big for git (Electron is ~240 Mo): publish it as a GitHub release asset, the site links there.
set -euo pipefail
cd "${0:A:h}/../windows"
ELECTRON_SKIP_BINARY_DOWNLOAD=1 npm install --no-audit --no-fund
npm run pack
OUT=../build/windows/Lueur-win32-x64
# Only the French and English interface strings.
find "$OUT/locales" -name '*.pak' ! -name 'fr.pak' ! -name 'en-US.pak' ! -name 'en-GB.pak' -delete
cd ../build/windows && rm -rf Lueur && cp -R Lueur-win32-x64 Lueur
rm -f ../../site/Lueur-Windows.zip && zip -qr -9 ../../site/Lueur-Windows.zip Lueur && rm -rf Lueur
ls -la ../../site/Lueur-Windows.zip
