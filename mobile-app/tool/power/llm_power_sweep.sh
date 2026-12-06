#!/usr/bin/env bash
# The pre-registered sweep (POWER_LLM_PROTOCOL.md): 5 balanced blocks over A-D, replacements for
# invalid runs, then analysis. Unattended: keeps the Mac awake, resumes (runs already done or filed
# as invalid are skipped), and each invalid run gets up to 3 replacement attempts at the end.
#   tool/power/llm_power_sweep.sh [OUT]          (default tool/out/power)
#   PILOT=1 tool/power/llm_power_sweep.sh        one pilot run of B only
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=${1:-tool/out/power}
mkdir -p "$OUT/invalid"
[ -z "${CAFFEINATED:-}" ] && CAFFEINATED=1 exec caffeinate -dimsu "$0" "$@"
cfg() { case $1 in A|orig_gpu) echo "gemma-4-E2B-it gpu";; B|lt_gpu) echo "lt-nov128 gpu";; C|orig_cpu) echo "gemma-4-E2B-it cpu";; D|lt_cpu) echo "lt-nov128 cpu";; esac; }
tag() { case $1 in A) echo orig_gpu;; B) echo lt_gpu;; C) echo orig_cpu;; D) echo lt_cpu;; esac; }
adb shell svc power stayon true
trap 'adb shell svc power stayon false' EXIT
if [ -n "${PILOT:-}" ]; then
  tool/power/llm_power_run.sh "$OUT" "pilot_$(date +%H%M)_lt_gpu" $(cfg B)
  exit
fi
done_or_filed() { [ -f "$OUT/$1.pftrace" ] || [ -f "$OUT/invalid/$1.reason" ]; }
i=0
for block in "A B D C" "B C A D" "C D B A" "D A C B" "A B D C"; do
  for c in $block; do
    i=$((i + 1))
    run="$(printf 'r%02d' $i)_$(tag $c)"
    done_or_filed "$run" && continue
    tool/power/llm_power_run.sh "$OUT" "$run" $(cfg $c) | tee -a "$OUT/sweep.log"
  done
done
# Replacements, in the order the invalid runs happened, numbered after the main runs.
n=20
for f in $(ls -tr "$OUT"/invalid/*.reason 2>/dev/null); do
  orig=$(basename "$f" .reason)
  [ -f "$OUT/invalid/$orig.replaced_by" ] && continue
  grep -q "^replaces " "$f" && continue   # a failed replacement itself; its original keeps trying
  t=${orig#r[0-9][0-9]_}
  for attempt in 1 2 3; do
    n=$((n + 1))
    while done_or_filed "$(printf 'r%02d' $n)_$t"; do n=$((n + 1)); done
    run="$(printf 'r%02d' $n)_$t"
    if tool/power/llm_power_run.sh "$OUT" "$run" $(cfg $t) | tee -a "$OUT/sweep.log" | grep -qv INVALID; then
      [ -f "$OUT/$run.pftrace" ] && { echo "$run" > "$OUT/invalid/$orig.replaced_by"; echo "$run replaces $orig" >> "$OUT/sweep.log"; break; }
    fi
    [ -f "$OUT/invalid/$run.reason" ] && echo "replaces $orig" >> "$OUT/invalid/$run.reason"
  done
done
python3 tool/power/llm_power_analyze.py "$OUT" | tail -40
python3 tool/power/llm_power_analyze.py "$OUT" --strict-gap --name summary_strict_gap > /dev/null
mkdir -p ~/models/gemma4/power && rsync -a "$OUT/" ~/models/gemma4/power/
echo SWEEP_DONE | tee -a "$OUT/sweep.log"
