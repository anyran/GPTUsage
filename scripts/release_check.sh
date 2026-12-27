#!/bin/zsh
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

scripts/run_tests.sh
result_file="$(mktemp "${TMPDIR:-/tmp}/gptusage-output.XXXXXXXX")"
trap 'rm -f -- "$result_file"' EXIT
DMG_PATH_FILE="$result_file" scripts/build_dmg.sh
IFS= read -r DMG_PATH < "$result_file"
scripts/verify_dmg.sh "$DMG_PATH"
print "Release checks passed"
