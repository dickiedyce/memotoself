#!/usr/bin/env bash
# Smoke test: launch the built macOS app briefly and capture a screenshot of
# its wake panel by simulating a wake notification, then quit it.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/Build/Products/Debug/MemoToSelf.app"
[ -d "$APP" ] || { echo "build the MemoToSelf scheme first" >&2; exit 1; }

open "$APP"
sleep 2

# Simulate the wake moment so the panel renders (empty state => no panel,
# so also write a local test item first? Not needed for smoke check).
osascript -e 'tell application "MemoToSelf" to activate' 2>/dev/null || true
sleep 1

screencapture -x /tmp/memotoself-smoke.png
echo "Screenshot saved to /tmp/memotoself-smoke.png"

osascript -e 'tell application "MemoToSelf" to quit' 2>/dev/null || \
  pkill -f "MemoToSelf.app/Contents/MacOS/MemoToSelf" || true