#!/usr/bin/env bash
# Deploy the watchOS app to a physical Apple Watch over the local network.
#
# Usage:
#   Scripts/deploy-watch.sh              # auto-pick the first paired watch
#   Scripts/deploy-watch.sh <udid>       # deploy to a specific watch
#
# Requirements:
#   - Xcode with watchOS DDI support for the watch's OS version (see note below)
#   - Watch paired, on the same network, unlocked
#
# Gotcha (learned 2026-12-07): the deploy needs a Developer Disk Image matching
# the WATCH's OS build. If the watch updated to an OS newer than what your Xcode
# ships DDIs for, every install fails with:
#   "Unable to find a valid DDI for the watchOS platform"
#   / "The developer disk image could not be mounted on this device."
# Fix: update Xcode (usually needs a macOS upgrade too), then re-run this script.
# Diagnose with: xcrun devicectl list preferredDDI
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIGURATION="${CONFIGURATION:-Debug}"
DERIVED_DATA="${DERIVED_DATA:-DerivedData}"

# --- find the watch ---------------------------------------------------------
if [ $# -ge 1 ]; then
  DEVICE_ID="$1"
else
  DEVICE_ID="$(xcrun devicectl list devices 2>/dev/null \
    | awk '/Apple Watch/ {print $NF; exit}')"
  if [ -z "$DEVICE_ID" ]; then
    echo "error: no Apple Watch found (is it paired and on this network?)" >&2
    exit 1
  fi
fi

echo "==> Watch: $DEVICE_ID"

# --- pick the watch's real UDID for the build destination --------------------
# xcodebuild wants the hardware UDID (00008310-...), devicectl accepts either.
WATCH_UDID="$(xcrun xctrace list devices 2>/dev/null \
  | grep -i "Apple Watch" | head -1 \
  | sed -E 's/.*\(([0-9A-F-]{20,})\).*/\1/')"

DESTINATION="generic/platform=watchOS"
if [ -n "$WATCH_UDID" ]; then
  DESTINATION="platform=watchOS,id=$WATCH_UDID"
fi

echo "==> Building MemoToSelf-watchOS ($CONFIGURATION) for $DESTINATION"
xcodebuild -project MemoToSelf.xcodeproj \
  -scheme MemoToSelf-watchOS \
  -configuration "$CONFIGURATION" \
  -destination "$DESTINATION" \
  -derivedDataPath "$DERIVED_DATA" \
  -allowProvisioningUpdates \
  build 2>&1 | tail -5

APP="$DERIVED_DATA/Build/Products/$CONFIGURATION-watchos/MemoToSelf-watchOS.app"
if [ ! -d "$APP" ]; then
  echo "error: build products not found at $APP" >&2
  exit 1
fi

echo "==> Installing to watch"
xcrun devicectl device install app --device "$DEVICE_ID" "$APP"

echo "==> Launching"
BUNDLE_ID="$(defaults read "$(pwd)/$APP/Info" CFBundleIdentifier 2>/dev/null \
  || echo com.dyce.memotoself.ios.watch)"
xcrun devicectl device process launch --device "$DEVICE_ID" "$BUNDLE_ID" \
  || echo "(launch skipped — open the app on the watch manually)"

echo "==> Done: $APP -> $DEVICE_ID"
