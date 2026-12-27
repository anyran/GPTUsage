#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

: "${SIGNING_IDENTITY:?Set SIGNING_IDENTITY to a Developer ID Application identity}"
: "${NOTARY_PROFILE:?Set NOTARY_PROFILE to an xcrun notarytool keychain profile}"

if [[ "$SIGNING_IDENTITY" == "-" ]]; then
  print -u2 "SIGNING_IDENTITY must be a Developer ID Application identity, not ad-hoc '-'."
  exit 2
fi

SIGNING_IDENTITY="$SIGNING_IDENTITY" zsh scripts/build_dmg.sh
DMG_PATH="$(find "$PROJECT_ROOT/dist" -maxdepth 1 -type f -name 'GPT-Usage-*.dmg' -print -quit)"
if [[ -z "$DMG_PATH" || ! -f "$DMG_PATH" ]]; then
  print -u2 "DMG was not produced."
  exit 1
fi

MOUNT_POINT="/Volumes/GPT Usage"
hdiutil detach "$MOUNT_POINT" -force >/dev/null 2>&1 || true
hdiutil attach -readonly -nobrowse "$DMG_PATH" >/dev/null
APP_PATH="$MOUNT_POINT/GPT Usage.app"

codesign --verify --deep --strict --verbose=2 "$APP_PATH"
codesign --display --verbose=4 "$APP_PATH" 2>&1 | sed -n '1,24p'
hdiutil detach "$MOUNT_POINT" -force >/dev/null

print "Submitting $DMG_PATH to Apple notarization service"
xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG_PATH"
xcrun stapler validate "$DMG_PATH"
spctl --assess --type open --context context:primary-signature --verbose=4 "$DMG_PATH"

print "Notarized $DMG_PATH"
