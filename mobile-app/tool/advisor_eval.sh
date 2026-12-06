#!/usr/bin/env bash
# Runs the Advisor evaluation (lib/advisor/eval_scenarios.dart) on a
# connected Android phone with the real Gemma model, and writes
# tool/out/advisor_eval_<date>.md and .json.
#
#   tool/advisor_eval.sh              all scenarios
#   tool/advisor_eval.sh rain         only scenarios whose id contains "rain"
#   GEMMA_BACKEND=cpu GEMMA_CONTEXT=2048 tool/advisor_eval.sh
#   EVAL_SET=holdout tool/advisor_eval.sh   the frozen held-out set (lib/advisor/eval_holdout.dart)
#   BUILD=profile tool/advisor_eval.sh      an AOT (profile) build via flutter drive: memory without the debug VM
#                                           (flutter drive refuses release builds on a phone)
#   NO_MEMPOLL=1 tool/advisor_eval.sh       no dumpsys memory polling (power runs: dumpsys itself costs CPU)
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
PKG=com.wheatagent.wheat_agent_mobile.farmer
# Largest total PSS and graphics memory while the evaluation runs, every 5 s.
poll="tool/out/advisor_eval_$stamp.meminfo"
( while [ -z "${NO_MEMPOLL:-}" ]; do
    adb shell dumpsys meminfo "$PKG" 2>/dev/null | awk '/TOTAL PSS:/{print "pss", $3} /^ *Graphics:/{print "gfx", $2}' >> "$poll"
    sleep 5
  done ) &
poller=$!
if [ -n "${BUILD:-}" ]; then run=(drive "--$BUILD" --keep-app-running --driver=test_driver/integration_test.dart --target=integration_test/advisor_eval_test.dart)
else run=(test integration_test/advisor_eval_test.dart --no-uninstall); fi
"$FLUTTER" "${run[@]}" --flavor farmer ${GEMMA_MODEL_PATH:+--dart-define=GEMMA_MODEL_PATH=$GEMMA_MODEL_PATH} \
  ${GEMMA_BACKEND:+--dart-define=GEMMA_BACKEND=$GEMMA_BACKEND} ${GEMMA_CONTEXT:+--dart-define=GEMMA_CONTEXT=$GEMMA_CONTEXT} ${EVAL_SET:+--dart-define=EVAL_SET=$EVAL_SET} \
  ${1:+--dart-define=EVAL_ONLY=$1} 2>&1 | tee "$log"
if [ "${GEMMA_BACKEND:-gpu}" = gpu ] && grep -q 'backend=cpu' "$log"; then
  echo "WARNING: Gemma fell back to the CPU (GPU engine failed to start); this is a CPU run"
fi
kill "$poller" 2>/dev/null; wait "$poller" 2>/dev/null
adb shell am force-stop "$PKG"  # drive keeps the app installed (an uninstall wipes the models); stop it so it cannot inflate the next run

grep -o 'ADVISOREVAL-MD .*' "$log" | sed 's/^ADVISOREVAL-MD //' > "tool/out/advisor_eval_$stamp.md"
{ echo '['; grep -o 'ADVISOREVAL {.*' "$log" | sed 's/^ADVISOREVAL //' | paste -sd, -; echo ']'; } \
  > "tool/out/advisor_eval_$stamp.json"
if grep -q 'ADVISOREVAL skipped' "$log"; then
  echo "Skipped: the model is not on the phone. Open the Advisor in the app once, then run this again."
  exit 1
fi
pss=$(awk '$1=="pss"{if($2>m)m=$2} END{printf "%.2f", m/1048576}' "$poll")
gfx=$(awk '$1=="gfx"{if($2>m)m=$2} END{printf "%.2f", m/1048576}' "$poll")
echo "Peak total PSS (dumpsys) $pss GB, of which graphics $gfx GB." >> "tool/out/advisor_eval_$stamp.md"
head -3 "tool/out/advisor_eval_$stamp.md"; grep -E "^Backend|^Peak" "tool/out/advisor_eval_$stamp.md"
echo "Report: tool/out/advisor_eval_$stamp.md"
