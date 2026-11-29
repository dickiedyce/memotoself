#!/usr/bin/env bash
# Build a Release copy of the macOS app and package it as a DMG in ./dist.
# Requires the project to be generated first (Scripts/gen-project.sh).
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="MemoToSelf"
SCHEME="MemoToSelf"
BUILD_DIR="build"
DIST_DIR="dist"

rm -rf "$BUILD_DIR" "$DIST_DIR"
mkdir -p "$DIST_DIR"

xcodebuild \
  -project "${APP_NAME}.xcodeproj" \
  -scheme "$SCHEME" \
  -configuration Release \
  -derivedDataPath "$BUILD_DIR" \
  CODE_SIGN_IDENTITY="-" \
  build

APP_PATH=$(find "$BUILD_DIR/Build/Products/Release" -maxdepth 1 -name "*.app" | head -1)
[ -n "$APP_PATH" ] || { echo "error: app not found in build products" >&2; exit 1; }

STAGE="$DIST_DIR/${APP_NAME}-dmg"
mkdir -p "$STAGE"
cp -R "$APP_PATH" "$STAGE/"
ln -sf /Applications "$STAGE/Applications"

# Simple DMG (create-dmg is optional polish; hdiutil always works).
hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO \
  "$DIST_DIR/${APP_NAME}.dmg"
rm -rf "$STAGE"

echo "Built $DIST_DIR/${APP_NAME}.dmg"