#!/bin/bash
# Builds build/PerKey.app (universal by default) and signs it.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

VERSION="${VERSION:-0.1.1}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
UNIVERSAL="${UNIVERSAL:-1}"
APP="$ROOT/build/PerKey.app"

ARCH_FLAGS=()
if [ "$UNIVERSAL" = "1" ]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
fi

echo "==> Building PerKey $VERSION"
swift build -c release "${ARCH_FLAGS[@]}"
BIN="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)/PerKey"
if [ ! -x "$BIN" ]; then
    echo "error: binary not found at $BIN" >&2
    exit 1
fi

echo "==> Assembling app bundle"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Keep the build folder out of Spotlight, so a second "PerKey" does not show
# up next to the copy installed in /Applications.
touch "$ROOT/build/.metadata_never_index"
cp "$BIN" "$APP/Contents/MacOS/PerKey"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"

if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
fi

xattr -cr "$APP"

SIGN_ID="${SIGN_ID:--}"
if [ "$SIGN_ID" = "-" ]; then
    codesign --force --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
fi

codesign --verify --strict "$APP"
# Refresh the LaunchServices record, so macOS can relaunch the app after a
# permission change without stale-registration failures.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -f "$APP" >/dev/null 2>&1 || true
echo "==> Built $APP"
lipo -info "$APP/Contents/MacOS/PerKey" 2>/dev/null || file "$APP/Contents/MacOS/PerKey"
