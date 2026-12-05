#!/bin/bash
# Compile ConvertDock et assemble build/ConvertDock.app (signature ad hoc).
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-release}"
# Assemblé et signé hors du projet : dans un dossier synchronisé (iCloud), macOS ajoute des attributs que codesign refuse.
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/ConvertDock.app"

echo "▸ Compilation (${CONFIG})…"
swift build -c "$CONFIG" --arch arm64
BIN="$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)/ConvertDock"

echo "▸ Assemblage de ${APP}…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/ConvertDock"
# 7-Zip (LGPL, binaire officiel de 7-zip.org) : décompression RAR/7z complète.
# Téléchargé une fois dans build/7zip (version la plus récente pour macOS), puis embarqué dans l'app.
SEVENZIP="build/7zip"
if [[ ! -x "$SEVENZIP/7zz" ]]; then
  echo "▸ Téléchargement de 7-Zip…"
  mkdir -p "$SEVENZIP"
  # Les versions récentes sont publiées sur GitHub (ip7z/7zip) ; la page de 7-zip.org pointe vers la plus récente.
  URL="$(curl -fsSL https://www.7-zip.org/download.html \
    | grep -oE 'https://github\.com/ip7z/7zip/releases/download/[^"]+/7z[0-9]+-mac\.tar\.xz' | head -1)"
  [[ -n "$URL" ]] || { echo "7-Zip pour macOS introuvable sur 7-zip.org" >&2; exit 1; }
  curl -fsSL "$URL" | tar --no-xattrs --no-mac-metadata -xJf - -C "$SEVENZIP" 7zz License.txt
fi
cp "$SEVENZIP/7zz" "$APP/Contents/MacOS/7zz"
cp "$SEVENZIP/License.txt" "$APP/Contents/Resources/7-Zip License.txt"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# Numéro de version fourni par la CI (ex. VERSION=1.0.42 BUILD_NUMBER=42).
if [[ -n "${VERSION:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
if [[ -n "${BUILD_NUMBER:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
fi

echo "▸ Signature ad hoc…"
xattr -cr "$APP"  # attributs étendus (ex. 7zz extrait) refusés par codesign
codesign --force --deep --sign - "$APP"

mkdir -p build
rm -rf build/ConvertDock.app
ditto "$APP" build/ConvertDock.app
echo "✓ build/ConvertDock.app"
