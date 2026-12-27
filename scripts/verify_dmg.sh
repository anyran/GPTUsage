#!/bin/zsh
set -euo pipefail

if (( $# != 1 )) || [[ ! -f "$1" ]]; then
  print -u2 "Usage: $0 <installer.dmg>"
  exit 2
fi

DMG_PATH="$1"
hdiutil verify "$DMG_PATH" >/dev/null

# Only detach the volume mounted by this check, including on a failed assertion.
MOUNT_POINT="$(mktemp -d "${TMPDIR:-/tmp}/gptusage-mount.XXXXXXXX")"
mounted=0
cleanup() {
  if (( mounted )); then
    hdiutil detach "$MOUNT_POINT" >/dev/null || return 1
  fi
  if [[ -d "$MOUNT_POINT" ]]; then rmdir "$MOUNT_POINT"; fi
}
trap cleanup EXIT
hdiutil attach -readonly -nobrowse -mountpoint "$MOUNT_POINT" "$DMG_PATH" >/dev/null
mounted=1

APP_PATH="$MOUNT_POINT/GPT Usage.app"
codesign --verify --deep --strict "$APP_PATH"
lipo -verify_arch arm64 "$APP_PATH/Contents/MacOS/gptusage"
PLIST="$APP_PATH/Contents/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
if [[ "$(/usr/libexec/PlistBuddy -c 'Print :LSUIElement' "$PLIST")" != true ]]; then
  print -u2 "GPT Usage must launch as a menu-bar app at login"
  exit 1
fi
# The in-app updater accepts only this app identity, asset name and size.
if [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST")" != com.msoox.gptusage ||
      "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$PLIST")" != gptusage ||
      "${DMG_PATH:t}" != "GPT-Usage-$VERSION.dmg" ]] ||
   (( $(stat -f %z "$DMG_PATH") > 64 * 1024 * 1024 )); then
  print -u2 "Installer does not match the in-app updater requirements"
  exit 1
fi
if [[ -n "${RELEASE_TAG:-}" ]]; then
  if [[ "v$VERSION" != "$RELEASE_TAG" ]]; then
    print -u2 "Mounted version $VERSION and installer filename must match $RELEASE_TAG"
    exit 1
  fi
  print "Verified release version $RELEASE_TAG in the mounted app"
fi
[[ -s "$MOUNT_POINT/.DS_Store" && -s "$MOUNT_POINT/.background/install.png" ]] || {
  print -u2 "Installer layout or background is missing"
  exit 1
}
[[ "$(readlink "$MOUNT_POINT/Applications")" == /Applications ]] || {
  print -u2 "Installer is missing the Applications link"
  exit 1
}

# Scan binaries as well as text. Never echo matched data to the Actions log.
python3 - "$APP_PATH" <<'PY'
import re
import sys
from pathlib import Path

pattern = re.compile(
    rb"current@chatgpt|(?:test|pro|plus)@example|sk-[A-Za-z0-9_-]{20,}|"
    rb"gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|BEGIN [A-Z ]+ KEY",
    re.IGNORECASE,
)
root = Path(sys.argv[1])
for path in root.rglob("*"):
    if not path.is_symlink() and path.is_file() and pattern.search(path.read_bytes()):
        sys.exit(f"Possible credential or seeded data found in {path.relative_to(root)}")
PY

shasum -a 256 "$DMG_PATH"
print "Verified DMG checksum, app signature, arm64 architecture, installer layout and bundle scan"
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
  print 'Release DMG passed integrity, signature, arm64, installer layout and bundle checks.' >> "$GITHUB_STEP_SUMMARY"
fi
