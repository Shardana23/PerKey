#!/bin/bash
# Builds PerKey.app and installs it in /Applications, then launches it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="${VERSION:-0.1.2}"
DEST="/Applications/PerKey.app"

./scripts/build-app.sh

echo "==> Installing in $DEST"
# Quit a running copy so the bundle can be replaced.
osascript -e 'quit app "PerKey"' >/dev/null 2>&1 || true
sleep 1

if [ -w /Applications ]; then
    rm -rf "$DEST"
    ditto "$ROOT/build/PerKey.app" "$DEST"
else
    sudo rm -rf "$DEST"
    sudo ditto "$ROOT/build/PerKey.app" "$DEST"
fi

echo "==> Launching"
open "$DEST"
echo "Installed $VERSION at $DEST"
