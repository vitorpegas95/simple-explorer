#!/bin/bash
# Builds "build/Simple Explorer.app". SIGN_IDENTITY: certificate to sign with, or "-" for ad hoc.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="build/Simple Explorer.app"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
plutil -lint -s Resources/*.lproj/*
# The icon does not depend on the build, so both run in parallel.
swift scripts/icon.swift build/AppIcon.iconset & ICON=$!
swift build -c release --arch arm64
wait "$ICON"
cp "$(swift build -c release --arch arm64 --show-bin-path)/SimpleExplorer" "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp -R Resources/*.lproj scripts/install-finder-action.sh LICENSE "$APP/Contents/Resources/"
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign "${SIGN_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
