#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

RUN_DIR="$(mktemp -d "${TMPDIR:-/tmp}/gptusage-tests.XXXXXXXX")"
trap 'rm -rf -- "$RUN_DIR"' EXIT
DERIVED_DATA_PATH="${DERIVED_DATA_PATH:-$RUN_DIR/DerivedData}"
RESULT_PATH="$RUN_DIR/Tests.xcresult"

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
  -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath "$DERIVED_DATA_PATH" \
  -resultBundlePath "$RESULT_PATH" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  INFOPLIST_KEY_LSUIElement=NO \
  test

# A successful build without any executed tests is not a green test run.
xcrun xcresulttool get test-results summary --path "$RESULT_PATH" > "$RUN_DIR/summary.json"
python3 - "$RUN_DIR/summary.json" <<'PY'
import json
import os
import sys

with open(sys.argv[1], encoding="utf-8") as report:
    result = json.load(report)
total, passed, failed, skipped = (
    result[key] for key in ("totalTestCount", "passedTests", "failedTests", "skippedTests")
)
summary = f"Swift Testing: {passed}/{total} passed, {failed} failed, {skipped} skipped"
print(summary)
if os.environ.get("GITHUB_STEP_SUMMARY"):
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as output:
        print(summary, file=output)
if result["result"] != "Passed" or not total or passed != total or failed or skipped:
    sys.exit("Expected a non-empty, fully passing test plan.")
PY
