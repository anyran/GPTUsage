#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

DERIVED_DATA_PATH="${DERIVED_DATA_PATH:-/private/tmp/gptusage-test-derived}"
rm -rf "$DERIVED_DATA_PATH"

# The test host is a menu-bar app. XCTest supplies XCTestConfigurationFilePath,
# which makes the app skip its production single-instance guard for this run.
# This allows unit tests to run even when GPT Usage is already open in the menu bar.
# UI tests remain available from Xcode, but are intentionally excluded from the
# release gate because the macOS runner cannot reliably activate LSUIElement
# applications on every host.
xcodebuild \
  -project "$PROJECT_ROOT/gptusage.xcodeproj" \
  -scheme gptusage \
  -testPlan gptusage \
  -sdk macosx \
  -destination 'platform=macOS' \
  -derivedDataPath "$DERIVED_DATA_PATH" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  INFOPLIST_KEY_LSUIElement=NO \
  test
