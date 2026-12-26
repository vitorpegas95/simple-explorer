#!/bin/bash
# Builds the DMG for a GitHub release. The version comes from Resources/Info.plist.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
DMG="build/SimpleExplorer-$VERSION.dmg"

./scripts/build-app.sh
mkdir build/dmg
ditto "build/Simple Explorer.app" "build/dmg/Simple Explorer.app"
ln -s /Applications build/dmg/Applications
hdiutil create -quiet -volname "Simple Explorer" -srcfolder build/dmg -format UDZO "$DMG"
hdiutil verify -quiet "$DMG"
shasum -a 256 "$DMG"
