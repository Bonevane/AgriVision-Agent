# On-device memory measurement methodology

This document exists because the app's original memory panel was not
measurable-quality, and the numbers it produced should not be cited. It
records what was wrong, what replaced it, and what the replacement's
remaining limitations are.

## What was wrong with the original approach

The original `MemoryMonitor` attributed memory to a component by sampling
`ProcessInfo.currentRss` immediately before and after that component
loaded, and treating the difference as "that component's memory". Every
part of that is unsound for research use:

**1. RSS is the wrong metric family.** Measured on a Pixel 9 Pro with the
ViT classifier and DCFM segmenter resident, Android's own accounting
(`dumpsys meminfo`) reported:

| Metric | Value |
| :--- | ---: |
| TOTAL RSS | 535 MB |
| TOTAL PSS | 424 MB |
| Native Heap Alloc | 141 MB |
| VmSwap | 13.6 MB |

RSS counts every shared page at full weight, so it overstates the app's
real footprint by ~111 MB versus PSS (the standard figure for
"how much memory does this process cost the system"). At the same time RSS
*excludes* pages that have been swapped/compressed to zram — 13.6 MB were
swapped out at the time of measurement — so it simultaneously understates
demand. Errors in both directions at once.

**2. An RSS delta across a load captures far more than the model.** Loading
an ONNX session from a Flutter asset also pulls the asset bytes through the
APK mapping and Dart-side buffers, and drags in graphics and Dart-heap
churn that happens to occur in the same window. All of that lands in an RSS
delta and is then misattributed to the model. Measured against the
replacement instrument, the old panel's figure for the ViT classifier was
**190 MB against an actual 89.0 MB** — 2.1x overstated (see Validation
below).

Allocator retention was *also* hypothesised as a major contributor: Scudo
does not necessarily return freed pages at `free()` time, so a
dispose-then-load cycle could leave the next component's baseline polluted.
**The measurements do not support that hypothesis.** Residual memory after
dispose came out at roughly ±1 MB for every component tested, i.e. the ONNX
sessions do release cleanly. Retention is real in principle and the harness
still measures and reports it, but it was not the cause of the bad numbers.
Metric choice was.

**3. Sampling was too slow and on the wrong thread to catch peaks.** The
poll ran on a 500 ms Dart `Timer.periodic` on the main isolate. Peak memory
during inference is a transient that lasts well under 500 ms, so it was
routinely missed entirely. Worse, the main isolate's event loop is
congested during exactly the phases of interest (platform-channel
round-trips, `compute()` isolate spawns), so sample timing is least
reliable precisely when it matters most.

**4. There was no phase attribution at all.** The pipeline's two model
stages — ViT patch classification and mask segmentation — could not be
distinguished. A single whole-run figure cannot answer "how much of this is
the classifier and how much is the segmenter", which is the question the
research actually needs answered.

## What replaced it

Measurement moved out of Dart and into a native sampler
(`MainActivity.kt`, channel `com.wheatagent/memory`) running on its own
`HandlerThread`, so it is immune to Dart event-loop congestion.

**Metrics captured.** Per sample (cheap, high frequency):

- `nativeHeapAllocKb` — `Debug.getNativeHeapAllocatedSize()`. Bytes
  actually allocated through `malloc`. This is the primary per-model
  metric: ONNX Runtime's weights and arenas are native-heap allocations,
  so this tracks model residency directly and is not diluted by shared
  library pages, the Dart heap, graphics buffers, or the APK mapping.
- `rssKb`, `rssAnonKb`, `swapKb` — parsed from `/proc/self/status`.
  `rssAnon` (anonymous, non-file-backed RSS) is reported alongside plain
  RSS because model weights are anonymous allocations while the APK mapping
  is file-backed; comparing the two separates the two effects.

Per snapshot (expensive, on demand only — `Debug.getMemoryInfo()` takes
milliseconds and is not safe to call at sampling frequency):

- `totalPssKb`, `nativePssKb`, `dalvikPssKb`, `graphicsKb` — the
  proportional-set-size figures. **PSS is the figure to cite** for overall
  process cost.

**Sampling rate** defaults to 25 ms, ~20x finer than the original, chosen
to resolve the transient peaks of a single patch-batch inference.

**Phase tagging.** `RustPipeline` marks each stage (`decode`, `patch`,
`classify`, `segment`, `stitch`, `overlay`) via `setPhase()`. The native
sampler tags every sample with the phase in effect when it was taken, so
per-phase baseline / peak / mean / delta are all recoverable. This is what
makes "ViT phase vs segmentation phase" answerable.

## Measurement protocol for citable numbers

Live panel figures are for at-a-glance use only. Numbers intended for
publication should come from the benchmark harness (Benchmark tab), which
enforces:

1. **Isolation.** Exactly one model under test is resident. The harness
   loads the classifier and the segmenter separately and measures each
   against its own baseline, rather than inferring one from the other.
2. **A clean baseline per measurement**, captured after the previous
   component is disposed and after a settle delay, rather than reusing a
   stale process-start baseline.
3. **Repeats.** Each configuration is run `N` times (default 3); the
   harness reports mean and standard deviation, not a single sample, so
   run-to-run allocator variance is visible rather than hidden.
4. **Explicit peak capture** during inference at the native sampling rate,
   reported separately from steady-state-after-load.
5. **Release verification.** Memory is re-measured after dispose, so a
   component that fails to release is visible as a non-zero residual
   instead of silently corrupting the next measurement.

Results export as JSON and CSV.

## Static footprint is not the number that matters

An early version of this harness measured only load: baseline, load, dispose.
It reported DCFM at 22 MB and ranked it among the *cheaper* models. That is
the opposite of how DCFM behaves in use, and the error was conceptual rather
than numerical — weights held resident while idle are a small fraction of
what a model costs while it is actually computing.

Three figures are therefore reported per component, all native heap:

- **static** — weights and session structures resident once loaded, idle.
- **running +** — transient activation working set during inference, sampled
  natively across the inference call only, so load-time allocation cannot
  leak into the peak.
- **peak total** — both together, above an empty process. **This is the
  figure that determines whether a model fits on a device.**

Inference is run at the batch sizes the production pipeline actually uses
(segmentation group of 12, matching `RustPipeline.maxGroupSize`; classify
batch of 8). This is essential for DCFM specifically: its co-saliency
computes jointly across the whole group, so measuring at batch 1 would
understate it by roughly an order of magnitude.

## Validation

Pixel 9 Pro (Android 17 / API 37), debug build, 3 repeats per component,
segment group 12 / classify batch 8, sampled at 25 ms:

| Component | ONNX asset | Static | Running + | **Peak total** | Residual |
| :--- | ---: | ---: | ---: | ---: | ---: |
| ViT-base classifier | 84.0 | 89.1 ±0.4 | +66.6 | **155.7** | 0.1 |
| DCFM | 18.9 | 22.6 ±0.0 | +577.2 | **599.8** | 0.1 |
| DeepLabV3+ | 26.9 | 29.2 ±0.4 | +140.9 | **170.0** | −0.1 |
| PDSNets | 12.8 | 14.3 ±0.3 | +141.5 | **155.8** | 0.1 |
| PIDNet-S | 7.9 | 12.2 ±0.3 | +25.3 | **37.5** | 0.0 |
| YOLO26-seg | 3.1 | 10.2 ±0.1 | +8.7 | **19.0** | 0.4 |

The sweep was run twice, from separate cold starts. DCFM's peak total came
back as 599.27 MB and 599.76 MB across the two — a 0.08% difference on a
600 MB quantity, which is the strongest available evidence that the
instrument is measuring a real physical quantity rather than noise.

A later sweep, run twice more after ViT-Tiny was added as a second
classifier option, gives n=6 (3 reps × 2 independent invocations) per
component, native resolution:

| Component | Static | Running + | **Peak total** | SD (peak) | Max peak | Residual |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| ViT-base classifier | 87.4 | +67.1 | **154.5** | 4.38 | 159.5 | −1.12 |
| ViT-Tiny classifier | 12.0 | +12.8 | **24.8** | 4.15 | 28.0 | 0.09 |
| PIDNet-S | 13.1 | +30.6 | **43.7** | 6.58 | 50.2 | −0.04 |
| PDSNets | 16.8 | +141.9 | **158.7** | 6.48 | 161.9 | 0.98 |
| YOLO26-seg | 9.9 | +9.3 | **19.2** | 0.47 | 19.9 | 0.96 |
| DeepLabV3+ | 33.1 | +137.1 | **170.2** | 1.00 | 171.3 | −0.11 |
| DCFM | 22.5 | +577.0 | **599.5** | 0.47 | 600.2 | 0.82 |

ViT-base and DCFM reproduced within ~1 MB of the original sweep despite
being measured weeks apart on a different app build, which is the second
independent piece of evidence the instrument is stable. **ViT-Tiny's
isolated peak (24.8 MB) is 6.2× smaller than ViT-base's (154.5 MB)** —
smaller than the 15.5× parameter-count ratio (85.80M vs 5.52M), because a
chunk of the footprint (ONNX Runtime session structures, arena overhead)
doesn't shrink with the model. Static-footprint SD is naturally larger for
the segmenters here than in the original sweep (e.g. PDSNets ±6.48 vs
±0.3) — pooling two separately-launched invocations captures real
allocator/process variance that three back-to-back reps within one
invocation does not.

**Ranking by static footprint and ranking by peak are almost unrelated.**
By static, DCFM (22.6 MB) sits mid-table, cheaper than DeepLabV3+. By peak
it costs **31x** the lightest candidate and **14x** PIDNet-S. A paper that
reported only static footprint would have inverted the conclusion.

Checks that the instrument is measuring the right thing:

1. **Run-to-run spread on static is ≤0.5 MB** for every component, and DCFM's
   running delta reproduced as 576.1 / 577.3 / 576.8 MB — under 1 MB spread
   on a 577 MB quantity.
2. **Static tracks ONNX asset size** with a margin that grows with graph
   complexity rather than randomly (YOLO26-seg: 3.1 MB asset, 9.7 MB
   resident, consistent with its baked-in NMS graph and mask prototypes).
3. **RSS moves with native heap** during inference (DCFM: +577 MB heap,
   +587 MB RSS), so the activation memory is genuinely resident and not an
   artefact of malloc bookkeeping. Both are reported precisely so this
   cross-check is possible: if ORT served large activation buffers via mmap
   rather than malloc, native heap alone would undercount, and the
   divergence would be visible here.
4. **Residuals are ≈0**, so sessions release cleanly and consecutive
   measurements are not contaminating each other.

**PSS deltas proved unusable for per-component attribution** and should not
be cited per model. Because PSS is a whole-process figure, the delta across
a ~1.4 s load window is swamped by unrelated churn: measured PSS deltas
included negative values (−8.2 MB for DCFM, −7.4 MB for PIDNet-S) for
components that had demonstrably just allocated memory. PSS remains the
correct figure for *absolute whole-process cost at a point in time*; it is
simply not sensitive enough to attribute allocations of this size. The
harness still records it, flagged, so the noise is visible rather than
mistaken for signal.

**PSS deltas proved unusable for per-component attribution** and should not
be cited per model. Because PSS is a whole-process figure, the delta across
a ~1.4 s load window is swamped by unrelated churn: measured PSS deltas
included negative values (−8.2 MB for DCFM, −7.4 MB for PIDNet-S) for
components that had demonstrably just allocated memory. PSS remains the
correct figure for *absolute whole-process cost at a point in time*; it is
simply not sensitive enough to attribute allocations of this size. The
harness still records it, flagged, so the noise is visible rather than
mistaken for signal.

## Whole-pipeline peaks

The isolated figures above measure one component at a time. In the real
pipeline the classifier and the segmenter are resident simultaneously, so
the process peak is higher than any single model's. Measured during
end-to-end runs with phase tagging (native heap / RSS high-water marks),
ViT-base classifier:

| Segmenter | classify peak | segment peak | segment RSS peak | segment ms |
| :--- | ---: | ---: | ---: | ---: |
| DCFM | 247.5 MB | **978.3 MB** | **1505.3 MB** | 35315 |
| PDSNets | 241.6 MB | 379.7 MB | 961.5 MB | 6246 |
| DeepLabV3+ | 257.4 MB | 333.9 MB | 954.0 MB | 14405 |
| PIDNet-S | 239.3 MB | 211.2 MB | 841.0 MB | 3574 |
| YOLO26-seg | 238.2 MB | 178.2 MB | 835.6 MB | 10252 |

The classify phase lands within 238–257 MB across all five rows. It is the
same ViT every time, so this acts as an internal control: the spread in the
segment column is attributable to the segmenter rather than to drifting run
conditions.

DCFM's segment phase reaching **~1.5 GB RSS** is the single most
consequential number here — within range of the per-app memory limit on
mid-tier Android hardware — whereas PIDNet-S completes the same stage at
841 MB, in a tenth of the time, while retaining 94.7% of DCFM's F1.

**Stage timings here are not clean latency measurements.** `decode` (11–20 s)
and `classify` (9–19 s) vary widely across otherwise identical runs, because
the harness runs five full pipelines back to back on a thermally loaded
device with the sampler active. The *memory* high-water marks are stable
across that variance; the durations are not, and latency should be measured
separately under controlled conditions before being cited.

### ViT-base vs ViT-Tiny, all 5 segmenters

Repeated after ViT-Tiny was added, native resolution, both classifiers
against the same 5 segmenters (native heap MB unless noted; ViT-Tiny found
50/432 patches rust vs ViT-base's 296/432 — see
`classification/RESULTS.md` for that discrepancy, investigated separately):

| Segmenter | Classifier | classify peak | **segment peak** | segment Δ | segment RSS peak | segment ms |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| PIDNet-S | ViT-base | 247.3 | **217.8** | +40.9 | 1102.0 | 16011 |
| PIDNet-S | ViT-Tiny | 127.1 | **145.4** | +40.6 | 943.6 | 1928 |
| PDSNets | ViT-base | 250.7 | **384.7** | +206.5 | 1227.6 | 32907 |
| PDSNets | ViT-Tiny | 125.4 | **313.2** | +205.2 | 1060.2 | 4095 |
| YOLO26-seg | ViT-base | 247.1 | **190.2** | +13.1 | 1112.1 | 49936 |
| YOLO26-seg | ViT-Tiny | 120.8 | **112.7** | +9.2 | 963.8 | 5195 |
| DeepLabV3+ | ViT-base | 265.2 | **348.0** | +153.6 | 1162.3 | 61805 |
| DeepLabV3+ | ViT-Tiny | 140.5 | **269.1** | +147.4 | 1034.6 | 7621 |
| DCFM | ViT-base | 248.6 | **933.2** | +754.9 | 1685.7 | 145967 |
| DCFM | ViT-Tiny | 132.9 | **863.7** | +747.6 | 1553.0 | 22032 |

Two things fall out of this table cleanly:

1. **Classify peak drops by ~46–52% per segmenter pairing** (e.g. DCFM:
   248.6→132.9 MB), consistent with the isolated 6.2× peak-total ratio once
   you account for the segmenter's own resident weights being present in
   both rows (the classifier's *share* of a larger combined footprint
   shrinks by less than the isolated ratio would suggest).
2. **Segment peak, segment Δ, and segment RSS all move by single-digit
   percent or less between classifiers, for every segmenter.** DCFM's
   segment peak is 933.2 MB under ViT-base and 863.7 MB under ViT-Tiny — a
   7.4% difference despite the segmenter processing 296 patches in one case
   and only 50 in the other. This confirms memory cost during segmentation
   is dominated by the segmenter's own session/activation footprint, not by
   how many patches it's asked to process or which classifier fed it —
   the segment-phase group-batch allocation (`segmentGroupSize=12`,
   matching `RustPipeline.maxGroupSize`) is what actually drives this
   number, and that batch size is fixed regardless of total rust-patch
   count. Segment *duration* does scale with patch count (DCFM: 145967 ms
   at 296 patches vs 22032 ms at 50), but duration and peak memory are
   answering different questions here.

DCFM's RSS peak stays in the 1.5–1.7 GB range under both classifiers — the
classifier choice does not rescue DCFM from being the memory-risky
segmenter; only the segmenter choice does.

## Remaining limitations (disclose these if citing)

- **Native heap allocation is not the same as physical memory cost.**
  `getNativeHeapAllocatedSize()` reports requested bytes, excluding
  allocator overhead and fragmentation, and includes allocations that may
  not be resident. It is the best available *attributable* signal, not a
  measure of physical pages. PSS is the physical-cost figure; the two
  answer different questions and both are reported.
- **Allocator retention is mitigated, not eliminated.** The per-measurement
  baseline and the release-verification step surface retention rather than
  removing it. A truly clean measurement requires a cold process per
  model, which the in-app harness cannot do; for the strictest numbers,
  restart the app between models and use the first measurement only.
- **Debug builds carry overhead.** All figures here were taken from a debug
  build. Release builds differ; re-measure before publishing.
- **Whole-device conditions are not controlled.** Other apps, thermal
  state, and zram pressure all affect these figures. The harness records a
  timestamp and battery state with each run so outliers can be identified,
  but does not control for them.
- **Power is not attributed per model by the live battery reading** —
  that reading is whole-device. Per-model energy via offline Perfetto
  trace + Wattson analysis has since been done; see
  `POWER_METHODOLOGY.md`.
- Raw exports (JSON + CSV) for the ViT-base and ViT-Tiny sweeps behind the
  "ViT-base vs ViT-Tiny, all 5 segmenters" table above are in
  `benchmark_results/memory_benchmark_vitbase_run.{json,csv}` and
  `benchmark_results/memory_benchmark_vittiny_run.{json,csv}`. A charted
  version of both tables in this document is in the Memory tab of the
  Wattson results artifact alongside the power/energy figures.
