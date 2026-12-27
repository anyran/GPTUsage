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

result_file="$(mktemp "${TMPDIR:-/tmp}/gptusage-output.XXXXXXXX")"
trap 'rm -f -- "$result_file"' EXIT
DMG_PATH_FILE="$result_file" SIGNING_IDENTITY="$SIGNING_IDENTITY" scripts/build_dmg.sh
IFS= read -r DMG_PATH < "$result_file"
scripts/verify_dmg.sh "$DMG_PATH"

print "Submitting $DMG_PATH to Apple notarization service"
xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG_PATH"
xcrun stapler validate "$DMG_PATH"
spctl --assess --type open --context context:primary-signature --verbose=4 "$DMG_PATH"

print "Notarized $DMG_PATH"
