#!/bin/bash
# Compila e instala a app em /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="build/Simple Explorer.app"
DEST="/Applications/Simple Explorer.app"

# Não substitui uma app de outra origem com o mesmo nome.
if [ -e "$DEST" ] && [ "$(defaults read "$DEST/Contents/Info" CFBundleIdentifier 2>/dev/null)" != "local.simple-explorer" ]; then
  echo "Já existe outra app em $DEST; nada foi alterado." >&2
  exit 1
fi

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# O ícone não depende da compilação: corre em paralelo.
swift scripts/icon.swift build/AppIcon.iconset & ICON=$!
swift build -c release
wait "$ICON"
cp .build/release/SimpleExplorer "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

# Um certificado estável evita que o macOS volte a pedir permissões a cada build; sem ele, assina ad hoc.
IDENTITY=$(security find-identity -v -p codesigning | awk '/"Apple Development/ {print $2; exit}')
codesign --force --sign "${IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"

rm -rf "$DEST"
ditto "$APP" "$DEST"
echo "Instalado: $DEST"
