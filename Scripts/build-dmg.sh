#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/Resources/Info.plist")"
APP_DIR="$ROOT_DIR/.build/packaged/XNotch.app"
OUTPUT_PATH="${1:-$ROOT_DIR/dist/XNotch-$VERSION.dmg}"

if [[ "$OUTPUT_PATH" != /* ]]; then
    OUTPUT_PATH="$ROOT_DIR/$OUTPUT_PATH"
fi

"$ROOT_DIR/Scripts/package-app.sh"
mkdir -p "$(dirname "$OUTPUT_PATH")" "$ROOT_DIR/.build"
STAGING_DIR="$(mktemp -d "$ROOT_DIR/.build/XNotch-DMG.XXXXXX")"
trap 'rm -rf "$STAGING_DIR"' EXIT

ditto "$APP_DIR" "$STAGING_DIR/XNotch.app"
ln -s /Applications "$STAGING_DIR/Applications"
hdiutil create \
    -volname "XNotch $VERSION" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$OUTPUT_PATH"

printf 'Created installer image: %s\n' "$OUTPUT_PATH"
