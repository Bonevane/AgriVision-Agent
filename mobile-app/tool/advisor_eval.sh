#!/usr/bin/env bash
# Runs the Advisor evaluation (lib/advisor/eval_scenarios.dart) on a
# connected Android phone with the real Gemma model, and writes
# tool/out/advisor_eval_<date>.md and .json.
#
#   tool/advisor_eval.sh              all scenarios
#   tool/advisor_eval.sh rain         only scenarios whose id contains "rain"
#
# The model must already be on the phone: open the Advisor in the app once.
set -uo pipefail
cd "$(dirname "$0")/.."
FLUTTER="${FLUTTER:-flutter}"
command -v "$FLUTTER" >/dev/null || FLUTTER="$HOME/development/flutter/bin/flutter"

. tool/phone_space_check.sh
mkdir -p tool/out
stamp=$(date +%Y-%m-%d_%H%M)
log="tool/out/advisor_eval_$stamp.log"
"$FLUTTER" test integration_test/advisor_eval_test.dart --flavor farmer --no-uninstall ${GEMMA_MODEL_PATH:+--dart-define=GEMMA_MODEL_PATH=$GEMMA_MODEL_PATH} \
  ${1:+--dart-define=EVAL_ONLY=$1} 2>&1 | tee "$log"

grep -o 'ADVISOREVAL-MD .*' "$log" | sed 's/^ADVISOREVAL-MD //' > "tool/out/advisor_eval_$stamp.md"
{ echo '['; grep -o 'ADVISOREVAL {.*' "$log" | sed 's/^ADVISOREVAL //' | paste -sd, -; echo ']'; } \
  > "tool/out/advisor_eval_$stamp.json"
if grep -q 'ADVISOREVAL skipped' "$log"; then
  echo "Skipped: the model is not on the phone. Open the Advisor in the app once, then run this again."
  exit 1
fi
head -3 "tool/out/advisor_eval_$stamp.md"
echo "Report: tool/out/advisor_eval_$stamp.md"
