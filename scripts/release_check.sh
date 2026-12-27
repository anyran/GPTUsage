#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

scripts/run_tests.sh

SIGNING_IDENTITY="${SIGNING_IDENTITY:--}" zsh scripts/build_dmg.sh
DMG_PATH="$(find "$PROJECT_ROOT/dist" -maxdepth 1 -type f -name 'GPT-Usage-*.dmg' -print -quit)"
[[ -n "$DMG_PATH" && -f "$DMG_PATH" ]] || { print -u2 "DMG not found"; exit 1; }

MOUNT_POINT="/Volumes/GPT Usage"
hdiutil detach "$MOUNT_POINT" -force >/dev/null 2>&1 || true
hdiutil attach -readonly -nobrowse "$DMG_PATH" >/dev/null
APP_PATH="$MOUNT_POINT/GPT Usage.app"
codesign --verify --deep --strict "$APP_PATH"
file "$APP_PATH/Contents/MacOS/gptusage" | grep -q 'arm64'
if rg -n -i '(current@chatgpt|test@example|pro@example|plus@example|sk-[A-Za-z0-9]{20,}|ghp_[A-Za-z0-9]{20,}|BEGIN [A-Z ]+ KEY)' "$APP_PATH"; then
  print -u2 "Sensitive or seeded data found in the app bundle"
  hdiutil detach "$MOUNT_POINT" -force >/dev/null
  exit 1
fi
hdiutil detach "$MOUNT_POINT" -force >/dev/null

shasum -a 256 "$DMG_PATH"
print "Release checks passed"
