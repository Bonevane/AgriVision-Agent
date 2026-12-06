#!/usr/bin/env bash
# One LLM power run (protocol: POWER_LLM_PROTOCOL.md). Waits for the thermal gate, records the
# phone's state, starts a Perfetto trace (ODPM rails + log markers), marks a 60 s idle window,
# runs the 24-question Advisor evaluation (profile build, no memory polling), stops the trace and
# pulls it with the eval log and a metadata file into OUT/.
#
#   tool/power/llm_power_run.sh OUT RUN_ID MODEL_FILE BACKEND
#   e.g. tool/power/llm_power_run.sh tool/out/power r01_lt_gpu lt-nov128 gpu
set -uo pipefail
cd "$(dirname "$0")/../.."
OUT=$1 RUN=$2 MODEL=$3 BACKEND=$4
PKG=com.wheatagent.wheat_agent_mobile.farmer
D=/storage/emulated/0/Android/data/$PKG/files
mkdir -p "$OUT"
meta="$OUT/$RUN.meta.json"

live() { adb shell dumpsys thermalservice | sed -n '/Current temperatures from HAL/,$p' | grep -m1 "mName=$1," | sed -n 's/.*mValue=\([0-9.]*\).*/\1/p'; }
status() { adb shell dumpsys thermalservice | sed -n 's/^Thermal Status: \([0-9]*\).*/\1/p' | head -1; }

# Thermal gate (as in POWER_METHODOLOGY.md): live BIG-cluster ≤ 41 °C and Thermal Status 0, no timeout.
adb shell am force-stop $PKG
locked() { adb shell dumpsys window | grep -q "isKeyguardShowing=true"; }
gate_start=$(date +%s)
while :; do
  # The test can't start behind the lock screen (flutter drive then waits forever): wake the screen
  # and wait for someone to unlock it. Stay-on-while-plugged keeps it from locking on its own.
  adb shell input keyevent KEYCODE_WAKEUP
  if locked; then echo "$(date '+%F %T') $RUN: waiting, phone is on the lock screen" >> "$OUT/status.log"; sleep 60; continue; fi
  big=$(live BIG); st=$(status)
  awk -v b="$big" 'BEGIN{exit !(b<=41.0)}' && [ "$st" = 0 ] && break
  sleep 20
done
gate_wait=$(( $(date +%s) - gate_start ))

batt=$(adb shell dumpsys battery)
bl() { echo "$batt" | sed -n "s/^ *$1: //p" | head -1 | tr -d '\r'; }
cat > "$meta" <<EOF
{"run": "$RUN", "model": "$MODEL", "backend": "$BACKEND", "context": 4096, "set": "dev24", "build": "profile",
 "started": "$(date -u +%Y-%m-%dT%H:%M:%SZ)", "gate_wait_s": $gate_wait,
 "big_c": $(live BIG), "skin_c": $(live VIRTUAL-SKIN), "thermal_status": $(status),
 "battery_level": $(bl level), "battery_status": $(bl status), "battery_temp_c": $(awk -v t="$(bl temperature)" 'BEGIN{print t/10}'),
 "ac_powered": "$(bl 'AC powered')", "git": "$(git rev-parse --short HEAD)$(git diff --quiet -- lib integration_test tool || echo -dirty)",
 "model_bytes": $(adb shell stat -c %s $D/$MODEL.litertlm | tr -d '\r'),
 "fingerprint": "$(adb shell getprop ro.build.fingerprint | tr -d '\r')"}
EOF

adb push tool/power/llm_power.cfg /data/misc/perfetto-configs/llm_power.cfg >/dev/null
adb shell rm -f /data/misc/perfetto-traces/llm_power.pftrace
# Perfetto cannot read logcat on this user build (SELinux denies logdr to traced_probes), so the
# markers come from logcat with CLOCK_MONOTONIC stamps; the analysis maps them onto the trace's
# BOOTTIME clock with the trace's clock snapshot.
adb logcat -v monotonic,usec -T 1 -s flutter:V POWERMARK:V > "$OUT/$RUN.logcat" 2>/dev/null &
logcat_pid=$!
adb shell perfetto --background --txt -c /data/misc/perfetto-configs/llm_power.cfg -o /data/misc/perfetto-traces/llm_power.pftrace >/dev/null
sleep 3
adb shell log -t POWERMARK idle_start
sleep 60
adb shell log -t POWERMARK idle_end

BUILD=profile NO_MEMPOLL=1 GEMMA_MODEL_PATH=$D/$MODEL.litertlm GEMMA_BACKEND=$BACKEND GEMMA_CONTEXT=4096 \
  tool/advisor_eval.sh > "$OUT/$RUN.eval.log" 2>&1 &
eval_pid=$!
# Watchdog: the test must start within 6 min (build + install + launch) and finish within 40 min.
why=""
t0=$(date +%s)
while kill -0 $eval_pid 2>/dev/null; do
  sleep 10
  el=$(( $(date +%s) - t0 ))
  if [ $el -gt 360 ] && ! grep -q ADVISOREVAL-BEGIN "$OUT/$RUN.logcat"; then why="test did not start within 6 min"; fi
  if [ $el -gt 2400 ]; then why="run longer than 40 min"; fi
  if [ -n "$why" ]; then
    pkill -P $eval_pid 2>/dev/null; pkill -f "flutter_tools.snapshot drive" 2>/dev/null; kill $eval_pid 2>/dev/null
    adb shell am force-stop $PKG
    break
  fi
done
wait $eval_pid 2>/dev/null
[ -z "$why" ] && ! grep -q "scenarios passed" "$OUT/$RUN.eval.log" && why="evaluation did not finish (no result line)"

adb shell log -t POWERMARK run_end
sleep 2
adb shell killall -INT perfetto 2>/dev/null
for _ in $(seq 30); do adb shell pidof perfetto >/dev/null || break; sleep 1; done
kill $logcat_pid 2>/dev/null
adb pull /data/misc/perfetto-traces/llm_power.pftrace "$OUT/$RUN.pftrace" >/dev/null
adb shell rm -f /data/misc/perfetto-traces/llm_power.pftrace
if [ -n "$why" ]; then
  mkdir -p "$OUT/invalid"
  mv "$OUT/$RUN".* "$OUT/invalid/" 2>/dev/null
  echo "$RUN: $why (watchdog, $(date '+%F %T'))" > "$OUT/invalid/$RUN.reason"
  echo "$RUN: INVALID, $why"
  exit 1
fi
echo "$RUN: $(grep -m1 -o '[0-9]* / [0-9]* scenarios passed' "$OUT/$RUN.eval.log") gate ${gate_wait}s trace $(stat -f %z "$OUT/$RUN.pftrace" 2>/dev/null) B"
