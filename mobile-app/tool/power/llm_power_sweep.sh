#!/usr/bin/env bash
# The pre-registered sweep (POWER_LLM_PROTOCOL.md): 5 balanced blocks over A-D, then analysis.
#   tool/power/llm_power_sweep.sh [OUT]          (default tool/out/power)
#   PILOT=1 tool/power/llm_power_sweep.sh        one pilot run of B only
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:-tool/out/power}
mkdir -p "$OUT"
cfg() { case $1 in A) echo "gemma-4-E2B-it gpu";; B) echo "lt-nov128 gpu";; C) echo "gemma-4-E2B-it cpu";; D) echo "lt-nov128 cpu";; esac; }
tag() { case $1 in A) echo orig_gpu;; B) echo lt_gpu;; C) echo orig_cpu;; D) echo lt_cpu;; esac; }
adb shell svc power stayon true
trap 'adb shell svc power stayon false' EXIT
if [ -n "${PILOT:-}" ]; then
  tool/power/llm_power_run.sh "$OUT" "pilot_$(date +%H%M)_lt_gpu" $(cfg B)
  exit
fi
i=0
for block in "A B D C" "B C A D" "C D B A" "D A C B" "A B D C"; do
  for c in $block; do
    i=$((i + 1))
    tool/power/llm_power_run.sh "$OUT" "$(printf 'r%02d' $i)_$(tag $c)" $(cfg $c) | tee -a "$OUT/sweep.log"
  done
done
python3 tool/power/llm_power_analyze.py "$OUT" | tail -40
python3 tool/power/llm_power_analyze.py "$OUT" --strict-gap --name summary_strict_gap > /dev/null
echo SWEEP_DONE | tee -a "$OUT/sweep.log"
