#!/usr/bin/env bash
# Gemma on a connected Android phone: load time, time to first token, decode
# speed and peak memory, for each .litertlm given (already pushed to the
# farmer app's external files folder, see gemma-shrink/README.md), on CPU and GPU.
#
#   tool/gemma_bench.sh gemma-4-E2B-it.litertlm gemma-4-E2B-it-trim.litertlm
#   BACKENDS=cpu tool/gemma_bench.sh gemma-4-E2B-it-trim-text.litertlm
#
# Writes tool/out/gemma_bench_<date>.jsonl (one GEMMABENCH line per event).
set -uo pipefail
cd "$(dirname "$0")/.."
FLUTTER="${FLUTTER:-flutter}"
command -v "$FLUTTER" >/dev/null || FLUTTER="$HOME/development/flutter/bin/flutter"
DIR=/storage/emulated/0/Android/data/com.wheatagent.wheat_agent_mobile.farmer/files/models
mkdir -p tool/out
out="tool/out/gemma_bench_$(date +%Y-%m-%d_%H%M).jsonl"
for f in "$@"; do
  for b in ${BACKENDS:-cpu gpu}; do
    log="tool/out/.gemma_bench_${f%.litertlm}_$b.log"
    # --no-uninstall: uninstalling would delete the models in the app's external folder.
    "$FLUTTER" test integration_test/gemma_bench_test.dart --flavor farmer --no-uninstall \
      --dart-define=GEMMA_MODEL_PATH="$DIR/$f" --dart-define=GEMMA_BACKEND="$b" > "$log" 2>&1
    grep -o 'GEMMABENCH {.*' "$log" | sed 's/^GEMMABENCH //' | tee -a "$out" | cut -c1-200
  done
done
echo "Results: $out"
