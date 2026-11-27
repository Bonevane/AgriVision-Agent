#!/usr/bin/env bash
# Screenshots of every farmer screen, checked and compared with the last
# approved set. See test_screens/harness.dart.
#
#   tool/screens.sh            one regular phone, normal text; then the report
#   tool/screens.sh all        small, regular and large phone, at 1x and 1.3x text
#   tool/screens.sh only ID    just the scenes whose id contains ID (e.g. "result")
#   tool/screens.sh approve    take the current shots as the baseline
#   tool/screens.sh report     rebuild the report without rendering
#
# Opens test_screens/out/report/index.html when done (macOS).
set -uo pipefail
cd "$(dirname "$0")/.."

FLUTTER="${FLUTTER:-flutter}"
DART="${DART:-dart}"
command -v "$FLUTTER" >/dev/null || FLUTTER="$HOME/development/flutter/bin/flutter"
command -v "$DART" >/dev/null || DART="$(dirname "$FLUTTER")/dart"

render() {
  rm -rf test_screens/out/shots test_screens/out/meta test_screens/out/report
  "$DART" run tool/gen_farmer_icons.dart
  "$FLUTTER" test test_screens --update-goldens --reporter compact "$@"
  local status=$?
  "$DART" run tool/screens_report.dart
  [[ "$OSTYPE" == darwin* && -z "${NO_OPEN:-}" ]] && open test_screens/out/report/index.html
  return $status
}

case "${1:-}" in
  "") render ;;
  all) render --dart-define=SCREENS_DEVICES=small,phone,large --dart-define=SCREENS_SCALES=1,1.3 ;;
  only) render "--dart-define=SCREENS_ONLY=${2:?scene id}" ;;
  approve) "$DART" run tool/screens_report.dart --approve ;;
  report) "$DART" run tool/screens_report.dart ;;
  *) echo "usage: tool/screens.sh [all | only ID | approve | report]" >&2; exit 2 ;;
esac
