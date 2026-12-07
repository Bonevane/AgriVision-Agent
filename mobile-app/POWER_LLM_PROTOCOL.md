# LLM energy protocol (pre-registered 7 Dec 2026)

Companion to `POWER_METHODOLOGY.md` (vision pipeline, Wattson). This file was committed **before**
any main-sweep data was collected; changes after that are listed under "Deviations" with the reason,
and the results section is added below them, not edited into the plan.

## Question

How much energy does the Advisor's language model use per question, and how much does the
compressed file (lt-nov128) change it compared with Google's file (gemma-4-E2B-it), on the GPU and
on the CPU?

## Why not Wattson

Wattson estimates CPU power from frequency and idle states with a device model. Gemma runs mostly on
the GPU and is memory-bound, and Wattson does not cover the GPU or DRAM. The Pixel 9 Pro has on-device
power monitors (ODPM): hardware energy counters per power rail, read through Perfetto's
`android.power` data source (`collect_power_rails`). 24 rails are reported, including `cpu.big`,
`cpu.mid`, `cpu.little`, `gpu`, `tpu`, `ddr.a/b/c`, `memory.interface`, `system.fabric`,
`display`, `modem` and `wifi.bt`. They measure the rails, not the battery, so they stay valid while the
phone is on USB power. They are still not a calibrated external meter (see Caveats).

## Fixed conditions

- Phone: Pixel 9 Pro (Tensor G4), build fingerprint recorded per run. USB connected (adb).
- App: farmer flavour, profile (AOT) build via `flutter drive`, commit recorded per run.
- Workload: the 24-question development set (`lib/advisor/eval_scenarios.dart`), one fixed sample
  farm, weather and forecast fixed in the test (no network use by the app), context 4,096 tokens.
  Constrained tool-call decoding is off for both files (the `GEMMA_MODEL_PATH` path; the smaller
  vocabulary needs it off, and the same path is used for Google's file so only the model differs).
- No memory polling during power runs (`NO_MEMPOLL=1`: `dumpsys meminfo` itself costs CPU).
- Screen on (`svc power stayon true`), brightness and radios left as they are; the primary metric
  excludes the display and radio rails.
- Thermal gate before every run, as in `POWER_METHODOLOGY.md`: live HAL `BIG` ≤ 41 °C and
  `Thermal Status` 0, no timeout, no warm-up run. Wait time is recorded.
- App force-stopped before each run; every run is a cold process.

## Configurations and order

| Code | Model file | Backend |
|---|---|---|
| A | gemma-4-E2B-it (2,588 MB) | GPU |
| B | lt-nov128 (1,142 MB) | GPU |
| C | gemma-4-E2B-it | CPU |
| D | lt-nov128 | CPU |

n = 5 runs per configuration, 20 runs, in balanced blocks so drift over the session (battery, room
temperature) is spread across configurations: A B D C / B C A D / C D B A / D A C B / A B D C
(a Williams square, then its first row again).

One pilot run (B) first checks the pipeline end to end. It is named `pilot*` and is never in a
reported figure.

## Measurement

Per run (`tool/power/llm_power_run.sh`): thermal gate, metadata, Perfetto trace starts
(`tool/power/llm_power.cfg`: rails and battery every 250 ms, CPU/GPU frequency events) together
with `adb logcat -v monotonic,usec` for the `flutter` and `POWERMARK` tags, a 60 s idle window
between `POWERMARK idle_start` / `idle_end`, then the evaluation. The test logs
`ADVISOREVAL-BEGIN` (start of loading), `ADVISOREVAL-LOADED` (model, guide and vision models
loaded), and for each question `ADVISOREVAL-START <id>` before it and its result line after it.
Log times are CLOCK_MONOTONIC; they are moved onto the trace's BOOTTIME clock with the trace's own
clock snapshots (BOOTTIME − MONOTONIC), which is exact while the phone doesn't suspend.

Energy over a window = the cumulative rail counter at the end minus at the start, each linearly
interpolated between the two nearest samples.

## Metrics (fixed in advance)

- **Primary: compute energy per question (J)**, over the 21 questions that use the model (see
  Pilot findings) = sum of `cpu.big`, `cpu.mid`, `cpu.little`,
  `cpu.mid.mem`, `gpu`, `tpu`, `ddr.a`, `ddr.b`, `ddr.c`, `memory.interface` and `system.fabric` over
  the question's window, averaged over those 21 questions in a run. A run gives one value; a
  configuration is summarised by mean ± sd over its runs and the 95% t interval.
- Secondary: net compute energy (minus the run's idle compute power × the question's duration);
  all-rails energy per question; GPU, CPU and memory shares; seconds per question; average compute
  power; loading energy and time (`BEGIN` → `LOADED`); idle power.
- Comparison of the two files on the same backend: ratio of mean J/question (lt-nov128 over
  Google's) with a 95% percentile bootstrap interval over runs (10,000 resamples, seed 1), and an
  exact two-sided Wilcoxon signed-rank test over the 24 questions (each question's energy averaged
  over runs).
- Tokens are not used: the app counts context tokens with each file's own tokenizer, and the two
  vocabularies differ, so per-token figures would not compare like with like.

## Validity rules (fixed in advance)

A run is invalid, reported in the "Invalid runs" list and replaced by a run of the same
configuration at the end of the sweep, if: a marker is missing, the number of question starts and
results differ, the backend in the log differs from the configured one, a compute rail is missing,
the rail samples have a gap over 1 s, or the phone suspended during the trace (the BOOTTIME −
MONOTONIC offset moved by more than 5 ms between the first and last clock snapshot). Wrong answers do **not** invalidate a run: the energy was
spent. No other outlier removal; every valid run is in the figures.

## Analysis

`python3 tool/power/llm_power_analyze.py tool/out/power` (standard library only; needs Perfetto's
`trace_processor`). It writes `questions.csv`, `runs.csv` and `summary.md`. Raw traces, eval logs
and metadata stay in `tool/out/power/` and are copied to `~/models/gemma4/power/` after the sweep.

## Caveats

- ODPM rails are the phone's own power monitors, not an external meter; their absolute accuracy is
  not verified here. Differences between configurations on the same phone are the more reliable
  figure.
- Rails measure power delivered to each rail, not battery drain (conversion losses and the battery
  are outside them).
- One phone, one workload, one sample farm. The 24 questions mix short rule answers, guide
  searches and two scan questions that also run the vision pipeline; the per-question table shows them
  separately.
- Some questions end in a fixed app answer without the model (for example the swallowed-spray
  emergency); they are in every configuration equally.

## Pilot findings (before the main sweep, folded into the plan above)

- Pilot 0: Perfetto's `android.log` data source records nothing on this user build (SELinux denies
  `traced_probes` the `logdr` socket), so the markers moved to logcat with monotonic timestamps and
  the clock-snapshot mapping above. The profile build prints the backend as `Backend gpu, context`,
  not `backend=gpu`; the backend check reads that line. Pilot 0's files are kept in
  `pilot0_no_logs/`.
- Pilot 1 (lt-nov128 GPU): the pipeline worked, and showed (a) the inference engine was built inside
  the first question (spray_now_en 39 s, loading only 4 s), so the test now calls
  `FlutterGemma.getActiveModel` before `ADVISOREVAL-LOADED`; (b) `photo_ur` is mostly the vision
  pipeline (183 s, CPU-heavy), and `swallowed_en` / `swallowed_roman` get a fixed answer without the
  model (≈0 J). The primary metric is therefore over the other **21 questions**; `photo_ur` and the
  24-question total are reported in their own columns. Logcat splits long result lines, so the
  analysis reads `id` and `passed` with a pattern instead of parsing the JSON.
- Pilot 2 (lt-nov128 GPU): loading 30.3 s / 18.4 J, spray_now_en 11.8 s; which_medicine_en 16.73 J
  (pilot 1: 16.72 J). No further changes.

## Deviations

1. **Gap rule narrowed (7 Dec, after runs r01–r02, before any comparison was computed).** The rule
   "rail samples have a gap over 1 s" was written to catch windows whose energy is interpolated
   across a long gap. Run r01 had gaps up to 1.29 s, all in the middle of `photo_ur` (the CPU is
   saturated by the vision pipeline, and the trace's 250 ms poll falls behind). The rail counters are
   cumulative energy, so a gap inside a window loses no energy; only a gap around a window boundary
   adds interpolation error. The rule now applies to the sample interval around each window
   boundary (idle, loading and question start/end); the largest gap anywhere is still reported per run
   (`max_rail_gap_s`). Seen before the change: r01/r02 group-average powers from
   `llm_power_check.py` (sanity check), not the configuration comparison. Sensitivity: the results
   section also reports the comparison with the original rule (runs with any gap over 1 s left out).
   Checks on r01/r02 (`tool/power/llm_power_check.py`): counters never decrease; per-question
   windows plus the gaps between them equal the whole window to 0.000001 J; GPU power is higher in the
   2 s after each START than before in 21/21 questions, and the step is largest with the markers
   unshifted (vs ±0.5, ±1, ±2 s), so the log-to-trace clock mapping is right to within a sample;
   repeated timestamps (≈360 per run) always carry the same value.
2. **Unattended running (7 Dec, after r03).** r03 (lt-nov128 CPU) hung: the phone was on the lock
   screen at launch and flutter drive's driver never connected. It was stopped by hand and filed in
   `invalid/` with its reason. To run overnight without anyone at the phone, the run script now wakes
   the screen and waits while the lock screen shows (logged in `status.log`), and a watchdog files a
   run as invalid if the test hasn't started 6 min after launch or the run passes 40 min. The sweep
   resumes after an interruption (finished and filed runs are skipped), runs under `caffeinate`,
   gives each invalid run up to 3 replacement attempts at the end (r21 onwards, same configuration,
   per the validity rules), and copies the raw data to `~/models/gemma4/power/`. Measurement,
   metrics and analysis are unchanged.
3. **Gradle cache cleared mid-sweep (7 Dec, after r06).** The Gradle cache was cleared by hand while
   the sweep ran; r07's build then took over 6 min and the watchdog filed it invalid (replaced at the
   end). The sweep was paused, one profile build was run outside any measurement to refill the cache,
   and the sweep resumed at r08 (r08's partial files, from before any question, were deleted). Builds
   happen on the Mac before the measured windows, so this does not touch the energy figures.

## Results (sweep finished 7 Dec 2026, 05:29)

20 valid runs, 5 per configuration (r03, r07, r08 invalid and replaced by r21–r23; reasons in
`summary.md`). All runs: 23/24 questions passed (the same one question fails in every configuration).
Full tables: `tool/out/power/summary.md` (copied with the traces to `~/models/gemma4/power/`).

**Primary: compute energy per question (21 model questions), mean ± sd over 5 runs, 95% t interval**

| Config | J/question | 95% CI | s/question | Avg compute W | All rails J/question |
|---|---|---|---|---|---|
| Google's file, GPU | 24.61 ± 0.86 | ±1.06 | 9.8 | 2.52 | 32.2 |
| lt-nov128, GPU | 23.25 ± 1.03 | ±1.28 | 10.0 | 2.33 | 30.9 |
| Google's file, CPU | 95.69 ± 7.96 | ±9.88 | 27.0 | 3.54 | 115.0 |
| lt-nov128, CPU | 67.24 ± 1.21 | ±1.51 | 18.7 | 3.59 | 80.4 |

| Backend | lt-nov128 / Google's | 95% bootstrap CI | Wilcoxon (21 questions) |
|---|---|---|---|
| GPU | 0.945 | 0.906–0.982 | W+ = 59, p = 0.05 |
| CPU | 0.703 | 0.659–0.751 | W+ = 15, p = 0.00013 |

- **CPU: lt-nov128 uses 30% less energy per question** (and answers 31% faster). The output layer is
  78,457 rows instead of 262,144, and on the CPU it is a large share of every token's work.
- **GPU: about 5% less**, a small but consistent difference (ratio CI excludes 1). Most of the GPU
  run's energy is the GPU and DRAM doing the same decoder work for both files.
- Per question the ratio varies (GPU 0.65–1.64, CPU 0.48–1.41) mainly because the two files answer
  differently (greedy decoding: different wording, tool paths, Urdu retries); e.g. yellow_rust_roman
  takes 28 s with lt-nov128 vs 15 s with Google's file on the GPU. This is why the Wilcoxon test over
  questions is weaker than the run-level ratio.
- Loading (model, guide and vision models, engine start): GPU 28.1 J / 15.7 s (Google's) vs
  17.4 J / 10.5 s (lt-nov128); CPU 9.9 J vs 13.6 J.
- Rough battery terms (all rails incl. display at the phone's brightness; the phone's learned capacity
  4,090 mAh at a nominal 3.87 V ≈ 57 kJ; ignores conversion and battery losses, so an upper bound):
  about 1,850 questions per charge on the GPU with lt-nov128 (Google's: 1,770), about 710 on the CPU
  (Google's: 495).
- `photo_ur` (vision pipeline + answer): 93–104 J on the GPU builds, 120–192 J on the CPU builds.

**Sensitivity**

- Original gap rule (Deviation 1): r01 drops out; GPU ratio 0.930 (0.893–0.952), CPU unchanged
  (`summary_strict_gap.md`).
- *Post hoc, not pre-registered:* r01 and r02 (one per GPU configuration, the first two runs) ran
  with the memory controller (MIF) at ~1,310 MHz average vs 2,070–2,235 MHz in every later run, so
  they were slower (13.7 vs 8.7–9.1 s/question) at lower power. Wi-Fi/BT and modem were busy during
  their idle windows (0.09–0.10 W vs 0.02 W later), and at r03 the notification shade, not the app,
  had focus; the likely cause is the phone being used or the app being covered, so it didn't get
  top-app performance boosts. Unproven. Without r01/r02: GPU 24.99 ± 0.10 vs 23.71 ± 0.13 J, ratio
  0.949 (0.943–0.954); same conclusion (`summary_posthoc_without_r01_r02.md`).
- Google's file on the CPU varies more (sd 8.0 J): r04 and r09 started from a cooler phone (gate wait
  0 s, BIG 35 °C) and used 103–105 J vs 88–92 J, the same cold-start effect `POWER_METHODOLOGY.md`
  found for the vision models.

**Caveats** as above: ODPM rails are the phone's own monitors, not an external meter; one phone,
one workload; the comparison between files on the same phone is the robust figure.
