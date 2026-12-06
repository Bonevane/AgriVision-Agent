#!/usr/bin/env bash
# Gemma on a connected Android phone: load time, time to first token, decode
# speed and peak memory, for each .litertlm given (already pushed to the
# farmer app's external files folder, see gemma-shrink/README.md), on CPU and GPU.
#
#   tool/gemma_bench.sh gemma-4-E2B-it.litertlm gemma-4-E2B-it-trim.litertlm
#   BACKENDS=cpu tool/gemma_bench.sh gemma-4-E2B-it-trim-text.litertlm
#   MAX_TOKENS="1024 2048 4096" tool/gemma_bench.sh gemma-4-E2B-it-trim-text.litertlm
#   EXTRA_DEFINES="--dart-define=GEMMA_PREFILL_CHUNK=128 --dart-define=GEMMA_SPECULATIVE=off" tool/gemma_bench.sh ...
#
# While each run goes, dumpsys meminfo is polled every 2 s; the largest total
# PSS and graphics (GPU) figures are written as a GEMMABENCH "dumpsys" line.
#
# Writes tool/out/gemma_bench_<date>.jsonl (one GEMMABENCH line per event).
set -uo pipefail
cd "$(dirname "$0")/.."
FLUTTER="${FLUTTER:-flutter}"
command -v "$FLUTTER" >/dev/null || FLUTTER="$HOME/development/flutter/bin/flutter"
PKG=com.wheatagent.wheat_agent_mobile.farmer
DIR=/storage/emulated/0/Android/data/$PKG/files
. tool/phone_space_check.sh
mkdir -p tool/out
out="tool/out/gemma_bench_$(date +%Y-%m-%d_%H%M).jsonl"
for f in "$@"; do
  for b in ${BACKENDS:-cpu gpu}; do
  for t in ${MAX_TOKENS:-4096}; do
    tag=$(echo "${EXTRA_DEFINES:-}" | tr -c "A-Za-z0-9" "_" | tail -c 40)
    log="tool/out/.gemma_bench_${f%.litertlm}_${b}_$t$tag.log"
    poll="tool/out/.gemma_bench_${f%.litertlm}_${b}_$t$tag.meminfo"
    : > "$poll"
    ( while true; do
        adb shell dumpsys meminfo "$PKG" 2>/dev/null |
          awk '/TOTAL PSS:/{print "pss", $3} /^ *Graphics:/{print "gfx", $2}' >> "$poll"
        sleep 2
      done ) &
    poller=$!
    # --no-uninstall: uninstalling would delete the models in the app's external folder.
    "$FLUTTER" test integration_test/gemma_bench_test.dart --flavor farmer --no-uninstall \
      --dart-define=GEMMA_MODEL_PATH="$DIR/$f" --dart-define=GEMMA_BACKEND="$b" \
      --dart-define=GEMMA_MAX_TOKENS="$t" ${EXTRA_DEFINES:-} > "$log" 2>&1
    kill "$poller" 2>/dev/null; wait "$poller" 2>/dev/null
    # flutter_gemma silently retries on the CPU when the GPU engine fails to start
    if [ "$b" = gpu ] && grep -q 'backend=cpu' "$log"; then
      echo "WARNING: $f fell back to the CPU (GPU engine failed to start); its numbers are not GPU numbers" | tee -a "$out"
    fi
    grep -o 'GEMMABENCH {.*' "$log" | sed 's/^GEMMABENCH //' | tee -a "$out" | cut -c1-200
    peak=$(awk '$1=="pss"{if($2>m)m=$2} END{print m+0}' "$poll")
    gfx=$(awk '$1=="gfx"{if($2>m)m=$2} END{print m+0}' "$poll")
    echo "{\"phase\":\"dumpsys\",\"file\":\"$f\",\"backend\":\"$b\",\"max_tokens\":$t,\"peak_total_pss_kb\":$peak,\"peak_graphics_kb\":$gfx}" | tee -a "$out"
  done
  done
done
echo "Results: $out"
