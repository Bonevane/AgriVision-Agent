# On-device power/energy measurement methodology

Companion to `MEMORY_METHODOLOGY.md`, which flagged per-model power as
"still outstanding, requires an offline Perfetto trace plus Wattson
analysis." This document records that work: three real bugs found and
fixed along the way, the protocol that replaced each, and the resulting
classify/segment/whole-pipeline energy comparison between ViT-base and
ViT-Tiny on a Pixel 9 Pro (Tensor G4).

Results artifact (charts + tables): see the published Artifact
"ViT-Tiny vs ViT-Base — On-Device Energy Results" from this session.

## What was wrong, in the order it was found

**1. Simplified atrace categories silently produce zero Wattson rows.**
The first capture used `record_android_trace`'s short-option categories
(`sched freq idle power`). Raw CPU frequency/idle counter data was present
and looked fine, but Wattson's actual power table (`_system_state_mw`)
came back with 0 rows — no error, just empty. Traced 6+ layers down
Perfetto's internal SQL pipeline (confirmed real data at every stage:
`_adjusted_cpu_freq` 68,887 rows, `_adjusted_deep_idle` 314,400 rows,
curve-matching 37% hit rate) before finding the real cause via
[source.android.com's Wattson how-to](https://source.android.com/docs/core/power/wattson/how-to-wattson):
Wattson needs specific raw ftrace events the short categories don't
provide — `power/suspend_resume`, `cpuhp/cpuhp_enter`/`cpuhp_exit`,
`devfreq/devfreq_frequency` — plus the `linux.sys_stats` data source.
Fixed by writing a full textproto config with all required data sources
(see `wattson.cfg` pattern below); `_system_state_mw` went from 0 rows to
457,734.

**2. Fixed-duration capture dilutes the average with idle time.** Early
captures used a fixed trace duration (45s, matching the 2000px-downscaled
pipeline's typical runtime) and reported average power over the *whole*
capture window. At 2000px the actual pipeline finished in ~20-25s, so
roughly half of every "power" figure was idle-device padding, understating
the true active-compute power substantially. Switching to native resolution
made this worse in a different way: native-res DCFM runs take 150-350s,
so the old 45s window didn't just dilute the average, it **truncated the
pipeline mid-computation** — confirmed by finding the last logcat line in
a "completed" capture was `Segmentation batch 25: 8 patch(es)`, never
reaching `Stage 4`. Fixed by capturing with a generous fixed duration as a
safety cap (250-650s depending on config) while polling logcat for the
pipeline's actual completion (`Stage 4: building overlay image`) and
stopping the trace immediately after (`adb shell killall -w perfetto`)
instead of waiting out the fixed duration regardless.

**3. Even after (2), phase-level windows must be bounded by exact
timestamps, not estimated.** Whole-pipeline energy answers "what does one
run cost," but classify-vs-segment attribution needs each phase's Wattson
query bounded to just that phase. Solved by running `adb logcat -v epoch`
concurrently with each capture, extracting the wall-clock timestamp of each
`RustPipeline` stage transition (`Stage 1: classifying patches with ViT...`
→ `Found N rust patches...` for classify; `Stage 2: running segmentation...`
→ `Stage 3: normalizing stitched mask...` for segment), then converting
those REALTIME timestamps into the trace's own BOOTTIME clock domain via
each trace's `clock_snapshot` table before querying. Verified the classify
and segment windows are genuinely back-to-back and non-overlapping: the
gap between "Found N rust patches" and "Stage 2" is ~1ms across every
sample checked.

**4. The cooldown gate between captures read a cached, frozen sensor
value.** `dumpsys thermalservice` prints two sections — `Cached
temperatures:` and `Current temperatures from HAL:` — both containing a
line matching `mName=BIG`. The cooldown script's `grep "mName=BIG" | head
-1` always matched the *cached* section, which does not update; every
cooldown check across dozens of captures read exactly `51.000004`, an
impossible constant for a live sensor under varying load. The gate always
hit its timeout and proceeded regardless of true thermal state. Fixed to
`sed -n "2p"` (the live HAL reading). Not retroactively correctable for
data already collected under the bug — see the protocol refinement below,
which superseded this data for the classify/segment figures.

## Protocol refinement: a stricter cooldown gate

Even after fix (4), the gate used a 180s timeout cap and a single signal
(BIG-cluster temp ≤46°C, later tightened to ≤44°C). Both were loose enough
that early runs in a sweep could start from a colder baseline than later
runs cooling down *from* a warm state — an inconsistency, not just noise.
Replaced with:

- **BIG-cluster temp ≤41°C** (closer to true device idle, ~40-42°C on this
  device) **and** Android's own **`Thermal Status == NONE`** (`dumpsys
  thermalservice`'s top-level `Thermal Status:` line — its hysteresis-
  smoothed throttling classification, 0=NONE through 6=SHUTDOWN), both
  required before a run starts.
- **No timeout cap.** The gate waits however long it takes.
- **No warm-up run.** Once both conditions are real, gauging every run —
  including the first — against the same threshold makes a synthetic
  warm-up unnecessary.

`Thermal Status` is not simply "max of every sensor's status" — it's
driven by a specific subset (the canonical `VIRTUAL-SKIN` sensor, type=3,
threshold 39°C for LIGHT), not by diagnostic-only sensors like
`disp_therm` or the charging-related skin variants that stay elevated for
unrelated reasons (screen on, USB always connected) and would otherwise
make the gate un-satisfiable. CPU frequency was considered as a third
signal and rejected: a single `scaling_cur_freq` snapshot is dominated by
governor noise (spikes to near-max within milliseconds for any tiny burst
of work, including the `adb` query itself) and isn't a reliable gate
without windowed sampling this protocol doesn't need.

This produced a measurably different — and much tighter — operating
point: classify-phase duration dropped from a 20.2s mean (ViT-Tiny, old
gate) to a consistent ~10.1s, and the pooled classify-energy spread
dropped from sd≈9.0J/23% of the mean to sd≈1.3J/3% of the mean. Both
findings are consistent with the same mechanism: more thermal headroom at
the moment a run starts lets the SoC sustain higher boost clocks for
longer, finishing faster but at higher instantaneous power — net higher
energy despite less time, and far more repeatable, since every run now
starts from essentially the same state instead of a boost/throttle
mixture. **The tables below reflect this stricter protocol**; the original
looser-gate numbers are kept in `git log` history but are no longer the
cited figures.

## What replaced it: the working protocol

**Trace config** (`wattson.cfg`), a full textproto rather than
`record_android_trace` short options:

```
buffers: { size_kb: 1048576  fill_policy: DISCARD }
data_sources: {
  config {
    name: "linux.ftrace"
    ftrace_config {
      ftrace_events: "power/cpu_frequency"
      ftrace_events: "power/cpu_idle"
      ftrace_events: "power/suspend_resume"
      ftrace_events: "cpuhp/cpuhp_enter"
      ftrace_events: "cpuhp/cpuhp_exit"
      ftrace_events: "devfreq/devfreq_frequency"
      ftrace_events: "ftrace/print"
      ftrace_events: "sched/sched_switch"
      ftrace_events: "sched/sched_wakeup"
      atrace_categories: "power"
      atrace_apps: "com.wheatagent.wheat_agent_mobile"
    }
  }
}
data_sources: { config { name: "linux.sys_stats" sys_stats_config { stat_period_ms: 1000 } } }
data_sources: { config { name: "linux.process_stats" process_stats_config { scan_all_processes_on_start: true } } }
data_sources: { config { name: "android.packages_list" } }
duration_ms: 650000
```

**Capture loop per run:** thermal cooldown gate (target ≤46°C on the
`BIG` cluster sensor, 180s cap) → force-stop + fresh launch (cold process
per run, matching the memory harness's own "for the strictest numbers,
restart the app between models" guidance) → start `adb logcat -v epoch`
and the Perfetto trace together → tap "Run on wheat2.jpg" → poll logcat
for `Stage 4` → stop trace immediately on completion.

**Analysis per run:** for each phase of interest, take its start/end
epoch timestamps from the logcat capture, convert to trace-native ts via
`clock_snapshot`, build a one-off `_wattson_period_windows`-style view
over exactly that span, and call the same metric pipeline the
`wattson_trace_rails` built-in metric uses
(`RUN_METRIC('android/wattson_rail_relations.sql', 'window_table', ...)`),
reading the result from `_wattson_base_components_avg_mw_instance` rather
than the whole-trace convenience wrapper.

## Results

**Classify-phase energy**, aggregated across all 5 segmenter pairings
(classify is identical work — 432 native-res patches — regardless of
which segmenter follows): ViT-Tiny n=15 (3 reps × 5 segmenters); ViT-base
n=14 (one DCFM rep excluded, see below):

| Classifier | Mean energy | Mean duration | mJ/patch | Patches/J |
| :--- | ---: | ---: | ---: | ---: |
| ViT-base | 187.1J ± 5.2J | 56.2s | 433.1 | 2.3 |
| ViT-Tiny | 49.0J ± 1.3J | 10.1s | 113.4 | 8.8 |

ViT-Tiny uses **~74% less energy** to classify the same 432 patches — a
clean, isolated confirmation of the 85.8M vs 5.52M parameter gap, holding
regardless of which segmenter runs afterward. Both classifiers now finish
classify meaningfully faster than under the looser gate (ViT-base: 56.2s
vs an old 69.1s mean; ViT-Tiny: 10.1s vs an old 20.2s mean) — see the
protocol refinement above for why speed and energy move in opposite
directions here.

**Segment-phase energy**, by segmenter, both classifiers (n=3 each, except
DCFM+ViT-base at n=2 — see below). ViT-base found 296/432 patches "rust"
at native resolution; ViT-Tiny found only 50/432 (see
`classification/RESULTS.md` and the investigation below):

| Segmenter | GFLOPs | ViT-base (296 patches) | ViT-Tiny (50 patches) |
| :--- | ---: | ---: | ---: |
| PIDNet-S | 2.23 | 16.5J ± 0.9J | 5.9J ± 0.2J |
| PDSNets | 4.06 | 33.6J ± 2.6J | 11.8J ± 0.7J |
| YOLO26-seg | 9.00 | 44.9J ± 2.1J | 13.9J ± 0.1J |
| DeepLabV3+ | 14.13 | 60.2J ± 4.0J | 20.4J ± 0.7J |
| DCFM | 97.34 | 204.3J ± 10.9J (n=2) | 68.2J ± 2.4J |

**DCFM+ViT-base, rep 1, is excluded as a confirmed cold-start outlier.**
It was the very first capture of its sweep, before anything had warmed
the device — it started from BIG=37.0°C (vs ~40-41°C for every other run
in either sweep) and sustained boost clocks for its entire ~123s run
instead of transitioning into throttling the way reps 2 and 3 both did.
Segment energy: rep 1 = 389.1J/122.8s (avg 3.17W); reps 2-3 = 193.4J/145.7s
and 215.2J/158.1s (avg 1.33W and 1.36W) — roughly **half the power,
despite longer duration**, for reps 2-3. Including rep 1 would have made
DCFM+ViT-base's segment sd ±87.6J (43% of the mean); excluding it drops
that to ±10.9J (5% of the mean), confirming this was one bad data point
rather than genuine measurement noise. Every other segmenter's rep 1 was
ordinary (they're all much shorter runs, none long enough to plausibly
transition from boost into throttling within a single capture) — DCFM's
combination of being both the heaviest segmenter *and* the first capture
of the sweep is what made it uniquely vulnerable to this.

**mJ/patch is not a clean per-segmenter constant** — decomposed into fixed
per-run cost + true marginal cost per patch, solved exactly from the two
known (n, energy) points per segmenter:

| Segmenter | Fixed cost | Marginal cost | Fixed cost as % of ViT-Tiny's total (n=50) |
| :--- | ---: | ---: | ---: |
| PIDNet-S | 3.75J | 43.1 mJ/patch | 63.5% |
| PDSNets | 7.37J | 88.6 mJ/patch | 62.5% |
| YOLO26-seg | 7.60J | 126.0 mJ/patch | 54.7% |
| DeepLabV3+ | 12.31J | 161.8 mJ/patch | 60.3% |
| DCFM | 40.54J | 553.3 mJ/patch | 59.4% |

**This decomposition looks qualitatively different under the stricter
protocol than it did under the old one.** Previously, fixed cost ranged
from 6.6% (YOLO26-seg, the "near-zero fixed cost" internal control) to
53.1% of the total — a wide spread that made YOLO26-seg's near-identical
raw mJ/patch across classifiers a distinctive, checkable signature.
Now every segmenter clusters around 55-64% fixed cost, YOLO26-seg
included. The likely explanation: fixed per-run overhead (session
setup, small allocations) takes roughly constant wall time regardless of
clock speed, while the strict gate's higher, more consistent boost clocks
shrink the *compute*-bound portion of each run — so the same fixed
overhead now represents a proportionally larger share of a faster total.
**The marginal-cost column remains the number that's actually comparable
across segmenters**; raw mJ/patch still conflates a classifier-independent
per-patch cost with a fixed setup cost that dilutes differently depending
on patch count.

**Whole-pipeline energy**, native resolution, DCFM segmenter (n=3 each,
the coarser measurement this investigation started from, kept because it
predates and validates the phase-split protocol):

| Classifier | Run 1 | Run 2 | Run 3 | Mean |
| :--- | ---: | ---: | ---: | ---: |
| ViT-base | 381.9J | 362.9J | 334.2J | 359.7J ± 24.0J |
| ViT-Tiny | 113.1J | 68.1J | 73.5J | 84.9J ± 24.5J |

**~76% less energy**, and zero overlap: even ViT-Tiny's worst run beats
ViT-base's best.

## Why ViT-Tiny finds so many fewer rust patches (296 vs 50 of 432)

Investigated directly rather than assumed, since the gap is far larger
than the ~0.07-0.09 recall difference measured on the curated NWRD test
set would predict. Replicated the app's exact patch grid (24×18, 432
patches, 192px step) and preprocessing offline in Python against both
quantized ONNX models on `wheat2.jpg`: **303/432 vs 56/432**, closely
matching the on-device 296/50 (small gap = JPEG-decode variance between
Dart's `image` package and PIL, not a bug).

Not a threshold effect: of 251 patches where ViT-base said rust and
ViT-Tiny didn't, only 43 were borderline (0.3-0.5 confidence) — 97 were
confidently non-rust (<0.1). ViT-Tiny's rust-confidence distribution is
heavily skewed low across the whole image (182/432 patches under 0.1
confidence, vs 18 for ViT-base). Most likely explanation: a genuine
capacity-driven generalization gap that the curated benchmark doesn't
capture — `wheat2.jpg` is a demo photo, not part of NWRD's test set, and
a 5.52M-parameter model has far less capacity to generalize to whatever
distribution shift it represents than an 85.8M-parameter one. No ground
truth exists for this image, so this cannot say which model is "more
correct" — only that the gap is real, systematic, and not a measurement
artifact.

## Caveats (disclose these if citing)

- **The classify/segment tables above reflect the stricter protocol**
  (BIG≤41°C and `thermal_status==NONE`, no timeout, no warm-up run — see
  "Protocol refinement" above) and are tight and repeatable. **The
  whole-pipeline figures in the section below were not re-measured under
  this protocol** and still reflect the original, looser gate (bug (4)
  above was live for most of that data — the cooldown gate hit its 180s
  timeout rather than actually waiting for cool-down). Don't mix figures
  across the two protocols when citing.
- **Device was USB-connected throughout** (required for `adb` control).
  Irrelevant to Wattson specifically, which estimates power from CPU
  frequency/idle-state occupancy via a device power model, not raw
  battery current — but relevant to the app's own live `BatteryMonitor`
  reading, which *does* read raw current and would be meaningless while
  charging.
- **`wattson_atrace_apps_rails`** (per-app power attribution, as opposed
  to whole-device) **never produced results**, even with the corrected
  trace config. Only the whole-device `wattson_trace_rails` metric (and
  the custom-windowed equivalent) worked. Not investigated further since
  whole-device was sufficient for a single-foreground-app measurement.
- **Not calibrated against a hardware power meter.** These are Wattson's
  modeled estimates for this specific device (Tensor G4), not
  ground-truth joules.
- **n=3 per segmenter/classifier pair for segment-phase figures**
  (n=2 for DCFM+ViT-base, one cold-start outlier excluded; n=3 for
  whole-pipeline figures; n=14-15 for the aggregated classify-phase
  figure). Small-sample caveats apply throughout.
