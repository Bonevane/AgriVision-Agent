"""Energy per Advisor question from llm_power_run.sh traces (protocol: POWER_LLM_PROTOCOL.md).
Standard library only; trace_processor (Perfetto) reads the traces.

    python3 tool/power/llm_power_analyze.py OUT_DIR [--tp PATH] [--exclude RUN ...]

Writes OUT_DIR/questions.csv (one row per run x question), OUT_DIR/runs.csv (one row per run) and
OUT_DIR/summary.md. Runs named pilot* are analysed but kept out of the summary.
"""
import argparse
import bisect
import csv
import glob
import json
import math
import os
import random
import re
import statistics as st
import subprocess
import sys

# Rails that carry the model's work: CPU clusters, GPU, TPU, DRAM and the memory/fabric path.
COMPUTE = ["cpu.big", "cpu.mid", "cpu.little", "cpu.mid.mem", "gpu", "tpu", "ddr.a", "ddr.b", "ddr.c",
           "memory.interface", "system.fabric"]
GROUPS = {"cpu": ["cpu.big", "cpu.mid", "cpu.little", "cpu.mid.mem"], "gpu": ["gpu"],
          "memory": ["ddr.a", "ddr.b", "ddr.c", "memory.interface", "system.fabric"]}
# Not in the primary metric: photo_ur runs the vision pipeline on a photo (mostly not the language
# model); the swallowed questions get a fixed emergency answer without the model. Reported apart.
APART = {"photo_ur", "swallowed_en", "swallowed_roman"}
# Two-sided 95% t quantiles by degrees of freedom.
T95 = {1: 12.706, 2: 4.303, 3: 3.182, 4: 2.776, 5: 2.571, 6: 2.447, 7: 2.365, 8: 2.306, 9: 2.262,
       10: 2.228, 11: 2.201, 12: 2.179, 13: 2.160, 14: 2.145, 15: 2.131}


def tp(tp_bin, trace, sql):
    r = subprocess.run([tp_bin, "-Q", sql, trace], capture_output=True, text=True)
    if r.returncode:
        sys.exit(f"trace_processor failed on {trace}: {r.stderr[-500:]}")
    rows = list(csv.reader(r.stdout.splitlines()))
    # trace_processor prints a header row; skip any non-CSV preamble.
    first = re.match(r"select\s+(?:\w+\.)?(\w+)", sql).group(1)
    start = next(i for i, row in enumerate(rows) if row and row[0].strip('"') == first)
    return rows[start + 1:]


def load(tp_bin, trace, logcat):
    rails = {}
    for name, ts, v in tp(tp_bin, trace, "select t.name, c.ts, c.value from counter c join counter_track t "
                          "on c.track_id = t.id where t.name like 'power.rails.%' order by t.name, c.ts"):
        rails.setdefault(name[len("power.rails."):], ([], []))
        rails[name[len("power.rails."):]][0].append(int(ts))
        rails[name[len("power.rails."):]][1].append(float(v))
    # logcat -v monotonic stamps are CLOCK_MONOTONIC; the trace's timestamps are BOOTTIME.
    snaps = {}
    for sid, n, v in tp(tp_bin, trace, "select snapshot_id, clock_name, clock_value from clock_snapshot "
                        "where clock_name in ('MONOTONIC', 'BOOTTIME') order by snapshot_id"):
        snaps.setdefault(int(sid), {})[n.strip('"')] = int(v)
    offs = [d["BOOTTIME"] - d["MONOTONIC"] for _, d in sorted(snaps.items()) if len(d) == 2]
    offset = offs[0]
    # The offset only grows if the phone suspended during the trace; report it as a problem.
    drift_ms = (offs[-1] - offs[0]) / 1e6
    logs = []
    line_re = re.compile(r"^\s*(\d+)\.(\d+)\s+\d+\s+\d+\s+\w\s+(\S+)\s*:\s?(.*)$")
    for line in open(logcat, errors="replace"):
        m = line_re.match(line.rstrip("\n"))
        if m:
            ns = int(m.group(1)) * 10**9 + int(m.group(2).ljust(9, "0")[:9])
            logs.append((ns + offset, m.group(4).strip()))
    return rails, logs, drift_ms


def at(series, t):
    """Cumulative rail energy (µJ) at time t, linear between samples."""
    ts, vs = series
    i = bisect.bisect_left(ts, t)
    if i == 0 or i == len(ts):
        raise ValueError("window outside the rail samples")
    t0, t1, v0, v1 = ts[i - 1], ts[i], vs[i - 1], vs[i]
    return v0 + (v1 - v0) * (t - t0) / (t1 - t0)


def energy(rails, names, t0, t1):
    return sum(at(rails[n], t1) - at(rails[n], t0) for n in names if n in rails) / 1e6  # J


def mean_ci(xs):
    m = st.mean(xs)
    if len(xs) < 2:
        return m, float("nan"), float("nan")
    sd = st.stdev(xs)
    return m, sd, T95.get(len(xs) - 1, 1.96) * sd / math.sqrt(len(xs))


def boot_ratio(a, b, n=10000, seed=1):
    """95% percentile bootstrap CI of mean(b)/mean(a), resampling runs within each group."""
    rnd = random.Random(seed)
    rs = sorted(st.mean(rnd.choices(b, k=len(b))) / st.mean(rnd.choices(a, k=len(a))) for _ in range(n))
    return rs[int(0.025 * n)], rs[int(0.975 * n) - 1]


def wilcoxon_exact(d):
    """Two-sided exact Wilcoxon signed-rank p for paired differences d (zeros dropped, average ranks)."""
    d = [x for x in d if x != 0]
    n = len(d)
    order = sorted(range(n), key=lambda i: abs(d[i]))
    ranks = [0.0] * n
    i = 0
    while i < n:
        j = i
        while j + 1 < n and abs(d[order[j + 1]]) == abs(d[order[i]]):
            j += 1
        for k in range(i, j + 1):
            ranks[order[k]] = (i + j) / 2 + 1
        i = j + 1
    w = sum(r for r, x in zip(ranks, d) if x > 0)
    # Distribution of W+ over 2^n sign patterns, on doubled ranks to keep ties integral.
    r2 = [int(round(2 * r)) for r in ranks]
    dist = {0: 1}
    for r in r2:
        nd = dict(dist)
        for s, c in dist.items():
            nd[s + r] = nd.get(s + r, 0) + c
        dist = nd
    total = 2 ** n
    mu = sum(r2) / 2
    obs = abs(2 * w - mu)
    p = sum(c for s, c in dist.items() if abs(s - mu) >= obs - 1e-9) / total
    return w, n, min(1.0, p)


def analyse_run(tp_bin, trace, logcat):
    rails, logs, drift_ms = load(tp_bin, trace, logcat)
    marks = {}
    starts, results = [], []
    for ts, msg in logs:
        if msg in ("idle_start", "idle_end", "run_end"):  # POWERMARK lines
            marks[msg] = ts
        elif "ADVISOREVAL-BEGIN" in msg:
            marks["begin"] = ts
        elif "ADVISOREVAL-LOADED" in msg:
            marks["loaded"] = ts
        elif "ADVISOREVAL-START " in msg:
            starts.append((ts, msg.split("ADVISOREVAL-START ", 1)[1].strip()))
        elif re.search(r"ADVISOREVAL \{", msg):
            # logcat splits long lines; id and passed come first in the result JSON.
            m = re.search(r'"id":"([^"]+)".*?"passed":(true|false)', msg)
            if m:
                results.append((ts, {"id": m.group(1), "passed": m.group(2) == "true"}))
    problems = []
    for k in ("idle_start", "idle_end", "begin", "loaded"):
        if k not in marks:
            problems.append(f"missing marker {k}")
    if len(starts) != len(results) or not starts:
        problems.append(f"{len(starts)} starts vs {len(results)} results")
    gaps = max((b - a for ts, _ in rails.values() for a, b in zip(ts, ts[1:])), default=0) / 1e9
    # Deviation 1 (POWER_LLM_PROTOCOL.md): the counters are cumulative, so a gap only matters where a
    # window boundary is interpolated inside it. Check the sample interval around every boundary.
    bounds = [marks[k] for k in ("idle_start", "idle_end", "begin", "loaded") if k in marks]
    bounds += [t for t, _ in starts] + [t for t, _ in results]
    bound_gap = 0.0
    for ts, _ in rails.values():
        for b in bounds:
            i = bisect.bisect_left(ts, b)
            if 0 < i < len(ts):
                bound_gap = max(bound_gap, (ts[i] - ts[i - 1]) / 1e9)
    if bound_gap > 1.0:
        problems.append(f"rail sampling gap {bound_gap:.2f} s at a window boundary")
    if abs(drift_ms) > 5:
        problems.append(f"phone suspended during the trace (clock offset moved {drift_ms:.0f} ms)")
    missing = [n for n in COMPUTE if n not in rails]
    if missing:
        problems.append(f"rails missing: {missing}")
    if problems:
        return None, problems
    idle_s = (marks["idle_end"] - marks["idle_start"]) / 1e9
    p_idle = energy(rails, COMPUTE, marks["idle_start"], marks["idle_end"]) / idle_s
    p_idle_all = energy(rails, list(rails), marks["idle_start"], marks["idle_end"]) / idle_s
    qs = []
    for (t0, sid), (t1, res) in zip(starts, results):
        if res.get("id") != sid:
            return None, [f"marker order: {sid} vs {res.get('id')}"]
        dur = (t1 - t0) / 1e9
        e = energy(rails, COMPUTE, t0, t1)
        row = {"id": sid, "passed": res.get("passed"), "seconds": round(dur, 3),
               "compute_J": round(e, 4), "compute_net_J": round(e - p_idle * dur, 4),
               "all_rails_J": round(energy(rails, list(rails), t0, t1), 4),
               "avg_compute_W": round(e / dur, 4)}
        for g, names in GROUPS.items():
            row[f"{g}_J"] = round(energy(rails, names, t0, t1), 4)
        qs.append(row)
    load_s = (marks["loaded"] - marks["begin"]) / 1e9
    run = {"idle_compute_W": round(p_idle, 4), "idle_all_rails_W": round(p_idle_all, 4),
           "load_s": round(load_s, 2), "load_compute_J": round(energy(rails, COMPUTE, marks["begin"], marks["loaded"]), 3),
           "questions": len(qs), "passed": sum(1 for q in qs if q["passed"]),
           "primary_questions": len([q for q in qs if q["id"] not in APART]),
           "mean_q_compute_J": round(st.mean(q["compute_J"] for q in qs if q["id"] not in APART), 4),
           "mean_q_compute_net_J": round(st.mean(q["compute_net_J"] for q in qs if q["id"] not in APART), 4),
           "mean_q_all_rails_J": round(st.mean(q["all_rails_J"] for q in qs if q["id"] not in APART), 4),
           "mean_q_seconds": round(st.mean(q["seconds"] for q in qs if q["id"] not in APART), 3),
           "photo_ur_compute_J": next((q["compute_J"] for q in qs if q["id"] == "photo_ur"), float("nan")),
           "photo_ur_seconds": next((q["seconds"] for q in qs if q["id"] == "photo_ur"), float("nan")),
           "set_total_compute_J": round(sum(q["compute_J"] for q in qs), 3),
           "max_rail_gap_s": round(gaps, 3), "max_boundary_gap_s": round(bound_gap, 3)}
    for g in GROUPS:
        run[f"mean_q_{g}_J"] = round(st.mean(q[f"{g}_J"] for q in qs if q["id"] not in APART), 4)
    return (run, qs), []


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--tp", default=os.path.expanduser("~/development/perfetto-tools/trace_processor"))
    ap.add_argument("--exclude", nargs="*", default=[])
    ap.add_argument("--strict-gap", action="store_true",
                    help="original pre-registered rule: drop runs with any rail gap over 1 s (sensitivity check)")
    ap.add_argument("--name", default="summary", help="output name (summary.md, <name>_runs.csv ...)")
    a = ap.parse_args()
    runs, qrows, bad = [], [], []
    for trace in sorted(glob.glob(os.path.join(a.out, "*.pftrace"))):
        rid = os.path.basename(trace)[:-len(".pftrace")]
        meta = json.load(open(os.path.join(a.out, rid + ".meta.json")))
        log = open(os.path.join(a.out, rid + ".eval.log"), errors="replace").read()
        backends = set(re.findall(r"Backend ([a-z]+), context", log))
        res, problems = analyse_run(a.tp, trace, os.path.join(a.out, rid + ".logcat"))
        if backends != {meta["backend"]}:
            problems.append(f"backend {sorted(backends)} != {meta['backend']}")
        if res and a.strict_gap and res[0]["max_rail_gap_s"] > 1.0:
            problems.append(f"strict rule: rail gap {res[0]['max_rail_gap_s']:.2f} s")
        if rid in a.exclude:
            problems.append("excluded on the command line")
        if problems:
            bad.append((rid, "; ".join(problems)))
            continue
        run, qs = res
        cfg = f"{meta['model']}/{meta['backend']}"
        runs.append({"run": rid, "config": cfg, **{k: meta[k] for k in ("gate_wait_s", "big_c", "skin_c",
                     "battery_level", "battery_status", "battery_temp_c", "git")}, **run})
        qrows += [{"run": rid, "config": cfg, **q} for q in qs]
    # Runs the sweep itself filed as invalid (watchdog, lock screen); their replacement is noted.
    for f in sorted(glob.glob(os.path.join(a.out, "invalid", "*.reason"))):
        rid = os.path.basename(f)[:-len(".reason")]
        why = " ".join(open(f).read().split())
        rep = os.path.join(a.out, "invalid", rid + ".replaced_by")
        if os.path.exists(rep):
            why += f" Replaced by {open(rep).read().strip()}."
        bad.append((rid, why))
    if not runs:
        sys.exit("no valid runs: " + str(bad))
    pre = "" if a.name == "summary" else a.name + "_"
    for name, rows in ((pre + "runs.csv", runs), (pre + "questions.csv", qrows)):
        with open(os.path.join(a.out, name), "w", newline="") as f:
            w = csv.DictWriter(f, fieldnames=list(rows[0]))
            w.writeheader()
            w.writerows(rows)

    main_runs = [r for r in runs if not r["run"].startswith("pilot")]
    cfgs = sorted({r["config"] for r in main_runs})
    L = ["# LLM energy per Advisor question (Pixel 9 Pro, ODPM rails)", "",
         "Compute = CPU clusters + GPU + TPU + DRAM + memory interface + fabric. Per-question figures are over",
         "the 21 questions that use the model (photo_ur, which runs the vision pipeline, and the two fixed",
         "emergency answers are apart: see the photo_ur and set-total columns). Net subtracts the run's",
         "own 60 s idle compute power over the question's duration. Mean ± sd over runs; ± is the 95% t interval",
         "of the run means. Pilot runs are not included.", "",
         "| Config | Runs | Passed | J/question (compute) | 95% CI | Net J/question | All rails J/question | "
         "GPU J | CPU J | Memory J | s/question | Avg compute W | Idle compute W | Load J | Load s | photo_ur J | photo_ur s | 24-question total J |",
         "|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|"]
    by = {c: [r for r in main_runs if r["config"] == c] for c in cfgs}
    for c, rs in by.items():
        m, sd, ci = mean_ci([r["mean_q_compute_J"] for r in rs])
        f = lambda k: st.mean(r[k] for r in rs)
        L.append(f"| {c} | {len(rs)} | {sum(r['passed'] for r in rs)}/{sum(r['questions'] for r in rs)} | "
                 f"{m:.2f} ± {sd:.2f} | ±{ci:.2f} | {f('mean_q_compute_net_J'):.2f} | {f('mean_q_all_rails_J'):.2f} | "
                 f"{f('mean_q_gpu_J'):.2f} | {f('mean_q_cpu_J'):.2f} | {f('mean_q_memory_J'):.2f} | "
                 f"{f('mean_q_seconds'):.1f} | {f('mean_q_compute_J') / f('mean_q_seconds'):.2f} | "
                 f"{f('idle_compute_W'):.2f} | {f('load_compute_J'):.1f} | {f('load_s'):.1f} | "
                 f"{f('photo_ur_compute_J'):.1f} | {f('photo_ur_seconds'):.0f} | {f('set_total_compute_J'):.0f} |")
    L += ["", "## Comparisons (same backend)", "",
          "Ratio = mean J/question of the second over the first, 95% bootstrap CI over runs (10,000 resamples,",
          "seed 1). Wilcoxon = exact two-sided signed-rank test over the 24 questions, each question's energy",
          "averaged over runs.", "",
          "| Backend | Compared | Ratio | 95% CI | Wilcoxon W+, n, p |", "|---|---|---|---|---|"]
    models = sorted({c.split("/")[0] for c in cfgs})
    for be in sorted({c.split("/")[1] for c in cfgs}):
        for i, m1 in enumerate(models):
            for m2 in models[i + 1:]:
                a1, a2 = by.get(f"{m1}/{be}"), by.get(f"{m2}/{be}")
                if not a1 or not a2:
                    continue
                x1 = [r["mean_q_compute_J"] for r in a1]
                x2 = [r["mean_q_compute_J"] for r in a2]
                lo, hi = boot_ratio(x1, x2)
                per = lambda cfg: {q: st.mean(r["compute_J"] for r in qrows
                                              if r["config"] == cfg and r["id"] == q and not r["run"].startswith("pilot"))
                                   for q in {r["id"] for r in qrows if r["config"] == cfg} - APART}
                p1, p2 = per(f"{m1}/{be}"), per(f"{m2}/{be}")
                w, n, p = wilcoxon_exact([p2[q] - p1[q] for q in sorted(set(p1) & set(p2))])
                L.append(f"| {be} | {m2} vs {m1} | {st.mean(x2) / st.mean(x1):.3f} | {lo:.3f}–{hi:.3f} | {w:g}, {n}, {p:.2g} |")
    L += ["", "## Runs", "", "| Run | Config | J/question | s/question | Passed | Gate wait s | BIG °C | Battery | Git |",
          "|---|---|---|---|---|---|---|---|---|"]
    for r in runs:
        L.append(f"| {r['run']} | {r['config']} | {r['mean_q_compute_J']:.2f} | {r['mean_q_seconds']:.1f} | "
                 f"{r['passed']}/{r['questions']} | {r['gate_wait_s']} | {r['big_c']} | {r['battery_level']}% | {r['git']} |")
    if bad:
        L += ["", "## Invalid runs (not in any figure)", ""] + [f"- {rid}: {why}" for rid, why in bad]
    open(os.path.join(a.out, a.name + ".md"), "w").write("\n".join(L) + "\n")
    print("\n".join(L))


if __name__ == "__main__":
    main()
