"""Sanity checks for llm_power_run.sh traces (POWER_LLM_PROTOCOL.md), one run at a time:

1. rail counters never decrease (no reset or wrap inside the trace);
2. sampling: median and largest gap per rail;
3. power levels: idle and per-question average W per rail group are physically plausible;
4. accounting: question windows + the gaps between them = BEGIN..last-result energy (interpolation
   and windowing add nothing and lose nothing);
5. alignment: GPU power in the 2 s before each ADVISOREVAL-START vs the 2 s after it (if the logcat
   clock mapping were off by seconds, the step would be smeared or reversed).

    python3 tool/power/llm_power_check.py tool/out/power/r01_orig_gpu
"""
import statistics as st
import sys

sys.path.insert(0, __import__("os").path.dirname(__file__))
import llm_power_analyze as A  # noqa: E402

run = sys.argv[1]
tp = sys.argv[2] if len(sys.argv) > 2 else __import__("os").path.expanduser("~/development/perfetto-tools/trace_processor")
rails, logs, drift = A.load(tp, run + ".pftrace", run + ".logcat")
print(f"{run}: {len(rails)} rails, clock offset drift {drift:.3f} ms")

dec = {n: sum(1 for a, b in zip(v, v[1:]) if b < a) for n, (t, v) in rails.items()}
print("1. decreasing steps:", {n: c for n, c in dec.items() if c} or "none")

gaps = [(b - a) / 1e6 for t, _ in rails.values() for a, b in zip(t, t[1:])]
print(f"2. sample gap ms: median {st.median(gaps):.0f}, max {max(gaps):.0f}")
# Where the largest gaps fall relative to the measured windows.
_t = rails["gpu"][0]
_big = sorted(((b - a) / 1e6, a) for a, b in zip(_t, _t[1:]))[-3:]
for g, a in _big:
    rel = [(m, (a - ts) / 1e9) for ts, m in logs if ts <= a][-1:]
    print(f"   gap {g:.0f} ms after: {rel[0][0][:40]!r} +{rel[0][1]:.1f} s" if rel else f"   gap {g:.0f} ms before any marker")

marks = {m: ts for ts, m in logs if m in ("idle_start", "idle_end", "run_end")}
starts = [(ts, m.split("START ")[1]) for ts, m in logs if "ADVISOREVAL-START " in m]
ends = [ts for ts, m in logs if "ADVISOREVAL {" in m]
begin = next(ts for ts, m in logs if "ADVISOREVAL-BEGIN" in m)
idle = (marks["idle_end"] - marks["idle_start"]) / 1e9
print("3. idle W:", {g: round(A.energy(rails, n, marks["idle_start"], marks["idle_end"]) / idle, 3)
                     for g, n in A.GROUPS.items()},
      "all rails", round(A.energy(rails, list(rails), marks["idle_start"], marks["idle_end"]) / idle, 3))
q_s = sum((e - s) / 1e9 for (s, _), e in zip(starts, ends))
print("   question avg W:", {g: round(sum(A.energy(rails, n, s, e) for (s, _), e in zip(starts, ends)) / q_s, 3)
                             for g, n in A.GROUPS.items()})
t, v = rails["gpu"]
dup = sum(1 for a, b in zip(t, t[1:]) if a == b)
peak = max((v[i + 1] - v[i]) / ((t[i + 1] - t[i]) / 1e9) / 1e6 for i in range(len(t) - 1) if t[i + 1] - t[i] > 100_000_000)
print(f"   GPU samples with a repeated timestamp: {dup}")
print(f"   GPU peak 250 ms power {peak:.2f} W")

inside = sum(A.energy(rails, A.COMPUTE, s, e) for (s, _), e in zip(starts, ends))
between = sum(A.energy(rails, A.COMPUTE, e, s2) for e, (s2, _) in zip(ends, starts[1:]))
whole = A.energy(rails, A.COMPUTE, starts[0][0], ends[-1])
print(f"4. questions {inside:.3f} J + gaps {between:.3f} J = {inside + between:.3f} J; whole window {whole:.3f} J; "
      f"difference {abs(whole - inside - between):.6f} J")

steps = []
for s, sid in starts:
    if sid in A.APART:
        continue
    before = A.energy(rails, ["gpu"], s - 2_000_000_000, s) / 2
    after = A.energy(rails, ["gpu"], s, s + 2_000_000_000) / 2
    steps.append((sid, before, after))
up = sum(1 for _, b, a in steps if a > b)
print(f"5. GPU W 2 s before vs after START: higher after in {up}/{len(steps)} questions; "
      f"median before {st.median(b for _, b, _ in steps):.3f} W, after {st.median(a for _, _, a in steps):.3f} W")
off = []
for shift_ms in (-2000, -1000, -500, 0, 500, 1000, 2000):
    sh = shift_ms * 1_000_000
    d = st.median(A.energy(rails, ["gpu"], s + sh, s + sh + 1_000_000_000) - A.energy(rails, ["gpu"], s + sh - 1_000_000_000, s + sh)
                  for s, sid in starts if sid not in A.APART)
    off.append((shift_ms, d))
print("   median GPU step (J, 1 s after minus 1 s before) if the markers were shifted by:",
      ", ".join(f"{k:+d} ms: {v:.3f}" for k, v in off))
