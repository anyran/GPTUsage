#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

APP_NAME="gptusage"
DISPLAY_NAME="GPT Usage"
DMG_BASENAME="GPT-Usage"
CONFIGURATION="${CONFIGURATION:-Release}"
RELEASE_TAG="${RELEASE_TAG:-}"
typeset -a version_settings=()
if [[ -n "$RELEASE_TAG" ]]; then
  tag_pattern='^v[0-9]+\.[0-9]+(\.[0-9]+)?$'
  if [[ ! "$RELEASE_TAG" =~ $tag_pattern || "$CONFIGURATION" != Release ]]; then
    print -u2 "Release builds require configuration Release and a tag like v1.1 or v1.1.1"
    exit 2
  fi
  version_settings+=("MARKETING_VERSION=${RELEASE_TAG#v}")
fi
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/gptusage-dmg.XXXXXXXX")"
trap 'rm -rf -- "$WORK_DIR"' EXIT
DERIVED_DATA_PATH="${DERIVED_DATA_PATH:-$WORK_DIR/DerivedData}"
DIST_PATH="${DIST_PATH:-$PROJECT_ROOT/dist}"
SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"

mkdir -p "$DIST_PATH"

xcodebuild \
  -project "$PROJECT_ROOT/gptusage.xcodeproj" \
  -scheme "$APP_NAME" \
  -configuration "$CONFIGURATION" \
  -sdk macosx \
  -derivedDataPath "$DERIVED_DATA_PATH" \
  -destination 'platform=macOS,arch=arm64' \
  ARCHS=arm64 \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  "${version_settings[@]}" \
  build

APP_PATH="$DERIVED_DATA_PATH/Build/Products/$CONFIGURATION/$APP_NAME.app"
if [[ ! -d "$APP_PATH" ]]; then
  print -u2 "Build succeeded but app bundle was not found at $APP_PATH"
  exit 1
fi

INFO_PLIST="$APP_PATH/Contents/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
if [[ -n "$RELEASE_TAG" && "v$VERSION" != "$RELEASE_TAG" ]]; then
  print -u2 "Built app version $VERSION does not match $RELEASE_TAG"
  exit 1
fi
DMG_PATH="$DIST_PATH/${DMG_BASENAME}-${VERSION}.dmg"
TEMP_DMG="$WORK_DIR/installer.dmg"

# Ad-hoc signing keeps local builds usable without a Developer ID certificate.
# Formal distribution passes SIGNING_IDENTITY="Developer ID Application: ...".
if [[ "$SIGNING_IDENTITY" == "-" ]]; then
  codesign --force --deep --sign - "$APP_PATH" >/dev/null
else
  codesign --force --deep --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$APP_PATH" >/dev/null
fi

STAGING_PATH="$WORK_DIR/staging"
mkdir -p "$STAGING_PATH"
cp -R "$APP_PATH" "$STAGING_PATH/$DISPLAY_NAME.app"
ln -s /Applications "$STAGING_PATH/Applications"

BACKGROUND_DIR="$STAGING_PATH/.background"
mkdir -p "$BACKGROUND_DIR"
BACKGROUND_GENERATOR="$WORK_DIR/make-dmg-background"
swiftc -module-cache-path "$WORK_DIR/ModuleCache" \
  "$PROJECT_ROOT/scripts/make_dmg_background.swift" \
  -o "$BACKGROUND_GENERATOR"
"$BACKGROUND_GENERATOR" "$BACKGROUND_DIR/install.png"

# Generate Finder's icon positions and background reference directly. This is
# deterministic and does not require Apple Events permission for Finder.
python3 "$PROJECT_ROOT/scripts/make_dmg_dsstore.py" \
  --output "$STAGING_PATH/.DS_Store" \
  --volume-name "GPT Usage" \
  --app-name "$DISPLAY_NAME.app" \
  --background-image "/.background/install.png" \
  --window-width 760 \
  --window-height 460

for attempt in 1 2 3; do
  rm -f "$TEMP_DMG"
  if hdiutil create \
    -volname "GPT Usage" \
    -srcfolder "$STAGING_PATH" \
    -ov \
    -format UDZO \
    "$TEMP_DMG" >/dev/null; then
    break
  fi
  if [[ "$attempt" -eq 3 ]]; then
    print -u2 "hdiutil could not create $TEMP_DMG"
    exit 1
  fi
  sleep 2
done

mv -f "$TEMP_DMG" "$DMG_PATH"
if [[ -n "${DMG_PATH_FILE:-}" ]]; then
  print -r -- "$DMG_PATH" > "$DMG_PATH_FILE"
fi
print -r -- "Created $DMG_PATH"
