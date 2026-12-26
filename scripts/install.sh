#!/bin/bash
# Builds the app and installs it in /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
DEST="/Applications/Simple Explorer.app"

if [ -e "$DEST" ] && [ "$(defaults read "$DEST/Contents/Info" CFBundleIdentifier 2>/dev/null)" != "local.simple-explorer" ]; then
  echo "Another app already exists at $DEST; nothing was changed." >&2
  exit 1
fi

# A stable certificate keeps macOS from asking for folder permissions again after each build.
IDENTITY=$(security find-identity -v -p codesigning | awk '/"Apple Development/ {print $2; exit}')
SIGN_IDENTITY="${IDENTITY:--}" ./scripts/build-app.sh

rm -rf "$DEST"
ditto "build/Simple Explorer.app" "$DEST"
echo "Installed: $DEST"
