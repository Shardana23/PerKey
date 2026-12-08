#!/bin/bash
# Packages build/PerKey.app as a DMG with a drag-to-Applications layout.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="${VERSION:-1.0.0}"
APP="$ROOT/build/PerKey.app"
DMG="$ROOT/build/PerKey-$VERSION.dmg"
STAGE="$ROOT/build/dmg"

if [ ! -d "$APP" ]; then
    echo "error: $APP not found; run scripts/build-app.sh first" >&2
    exit 1
fi

rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -volname "PerKey" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"

echo "==> $DMG"
