#!/usr/bin/env bash
# Generate MemoToSelf.xcodeproj from MemoToSelf.yml (requires xcodegen:
#   brew install xcodegen)
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v xcodegen >/dev/null; then
  echo "error: xcodegen not found — run: brew install xcodegen" >&2
  exit 1
fi

xcodegen generate --spec MemoToSelf.yml
echo "Generated MemoToSelf.xcodeproj"