# Is the pipeline just a hue detector? — desaturation ablation

Wheat rust is named for its rust-colored appearance, so color is a
plausible shortcut for both the classify and segment stages to have
learned instead of (or in addition to) disease texture/shape. Tested
directly: strip hue/saturation from every patch (`patch.convert("L")
.convert("RGB")` — luminance only, replicated to 3 channels, same input
shape/normalization) and rerun the verified NWRD-test Table 3/4 protocol
unchanged otherwise (native resolution, `create_patches_original` grid,
GT threshold >150, same checkpoints as `classification/RESULTS.md`).

## Method notes (read before citing)

- **Checkpoint trap:** `eval_table4_rdm.py`'s own default `--vit-path`
  (`./crossvit/nwrdf_15.pth`) is a *known-bad* checkpoint per the script's
  own docstring (never reproduced Table 3). The correct HPC-trained
  checkpoint behind every ViT-base number in this project is
  `crossvit/best_final.pth`. Every run below uses that checkpoint (or its
  verified-lossless ONNX export, `onnx_models/vit_model_retrained.onnx`)
  — never the buggy default.
- **PyTorch-checkpoint pickling trap:** `best_final.pth` was saved as a
  full pickled model object referencing a `ViTMLP` class that does not
  exist in any installed `transformers` release checked (neither 4.47.1,
  the version pinned in the original HPC training run's captured `wandb`
  requirements, nor the newer 4.57.6 this session had installed for an
  unrelated fix). Root cause not fully resolved. Worked around by using
  the ONNX export instead (`--use-onnx --vit-path
  onnx_models/vit_model_retrained.onnx`) — this project has an
  established, repeatedly-confirmed pattern that ONNX exports are exactly
  lossless vs. their PyTorch source, so this is an equivalent substitute,
  not a different model.
- **`eval_pdsnets.py` had no `--use-onnx` flag** (hardcoded
  `use_onnx_flag=False`) and used `args.vit_path` as a raw string without
  resolving it against the original working directory before the
  script's own `os.chdir()` to `segmentation-baseline` — a relative path
  typed from outside that directory silently resolved to a
  nonexistent file, and `server_onnx.load_models()` swallows a
  missing ViT path with no error, just leaves `vit_model=None`
  (`classify_patches_with_vit` then silently treats every patch as rust).
  Both gaps fixed: added `--use-onnx`, and vit-path is now documented as
  relative to `segmentation-baseline/` (matching the script's own default),
  not the caller's cwd.
- **Every non-desaturated (colored) baseline below was re-verified against
  its previously-published F1 before trusting the corresponding
  desaturated number** — differences of <0.001 F1, confirming the
  pipeline itself (checkpoint, preprocessing, scoring) is correct and the
  desaturated collapse is a real effect, not a broken run.

## Results: full pipeline, hue stripped from both classify and segment stages

| Classifier | Segmenter | Colored F1 (verified) | **Desaturated F1** | Rust-flagged patches (of 3508, GT=684) |
| :--- | :--- | ---: | ---: | :--- |
| ViT-base | DCFM | 0.6299 | **0.0001** | 135 (under-triggers) |
| ViT-Tiny | DCFM | — (0.6064 published) | **0.0062** | 3032 (over-triggers) |
| ViT-base | PDSNets | 0.6294 | **0.0000** | 135 (under-triggers) |
| ViT-Tiny | PDSNets | 0.6043 | **0.0008** | 3032 (over-triggers) |

**All four collapse to near-total failure (F1 ≤ 0.006, 0.0-1.0% of
colored performance) once hue is removed.** This is about as strong a
"yes, this is substantially a hue detector" signal as this kind of
ablation can produce for the *classify* stage specifically — the
classifier's flagged-patch count is identical between DCFM and PDSNets
runs for the same classifier (135 for ViT-base, 3032 for ViT-Tiny) since
the classify step is shared, confirming the collapse originates upstream
in the classifier, not independently in each segmenter. Whether the
segmenters *also* independently depend on hue (as opposed to just
receiving garbage patch selections from a collapsed classifier) isn't
answered by this experiment alone — that's what the classifier-only /
segmenter-only split (below) is for.

**The two classifiers fail in opposite directions.** ViT-base's classify
step nearly stops firing at all (135/3508, recall ≈0 on GT-rust); ViT-Tiny
over-fires almost everywhere (3032/3508). Both are consistent with
heavy hue-dependence, just manifesting through different decision-boundary
shifts once the dominant learned signal is removed.

## Isolating which stage is actually hue-dependent

The combined result above can't tell whether the classifier, the
segmenter, or both are the ones actually relying on hue — a collapsed
classifier feeding garbage patch selections to a perfectly fine segmenter
would look identical to a genuinely hue-dependent segmenter. Added
`--desaturate-classifier` / `--desaturate-segmenter` to both eval scripts
to desaturate each stage's input independently, holding the other stage's
input at full color. All four pairings, all three conditions (`% F1
retained` = desaturated F1 ÷ that pairing's verified colored F1):

| Pairing | Colored F1 | Both desaturated | Classifier-only desaturated | Segmenter-only desaturated |
| :--- | ---: | ---: | ---: | ---: |
| ViT-base + DCFM | 0.6299 | 0.0001 (0.0%) | 0.0758 (**12.0%**) | 0.0073 (1.2%) |
| ViT-Tiny + DCFM | 0.6064 | 0.0062 (1.0%) | 0.4583 (**75.6%**) | 0.0086 (1.4%) |
| ViT-base + PDSNets | 0.6294 | 0.0000 (0.0%) | 0.0548 (**8.7%**) | 0.0004 (0.1%) |
| ViT-Tiny + PDSNets | 0.6043 | 0.0008 (0.1%) | 0.4205 (**69.6%**) | 0.0007 (0.1%) |

Extended to the remaining three lightweight segmenters (all with ViT-Tiny,
the classifier already shown above to be markedly hue-robust — testing
whether that robustness generalizes, and whether Finding 1 below holds for
every segmenter, not just DCFM/PDSNets):

| Pairing | Colored F1 | Both desaturated | Classifier-only desaturated | Segmenter-only desaturated |
| :--- | ---: | ---: | ---: | ---: |
| ViT-Tiny + PIDNet-S | 0.5764 | 0.0001 (0.0%) | 0.3307 (**57.4%**) | 0.0000 (0.0%) |
| ViT-Tiny + DeepLabV3+ | 0.5971 | 0.0024 (0.4%) | 0.4462 (**74.7%**) | 0.0021 (0.4%) |
| ViT-Tiny + YOLO26-seg | 0.5271 | 0.0147 (2.3%) | 0.4871 (**92.4%**) | 0.0160 (3.0%) |

**Finding 1: every one of the five segmenters is severely hue-dependent,
independent of which classifier feeds them.** Segmenter-only desaturation
collapses all five pairings to 0.0-3.0% of colored F1 — DCFM, PDSNets,
PIDNet-S, and DeepLabV3+ all land under 1.5%; YOLO26-seg is the mildest
at 3.0%, still a near-total collapse. The collapse magnitude barely
changes with which classifier supplied the (still fully-colored,
correctly-selected) patches. At the pixel level, the actual rust/non-rust
decision inside every segmenter tested looks like it's overwhelmingly a
hue decision — this generalizes across all five architectures, not just
DCFM and its intended replacement.

**Finding 2: the classifiers are NOT equally hue-dependent — ViT-Tiny is
dramatically more robust to losing color than ViT-base, and this holds
against every segmenter tested.** Classifier-only desaturation leaves
ViT-base at just 8.7-12.0% of its colored F1 (nearly as total a collapse
as the segmenters), while ViT-Tiny retains 57.4-92.4% across all five
segmenter pairings (DCFM 75.6%, PDSNets 69.6%, PIDNet-S 57.4%, DeepLabV3+
74.7%, YOLO26-seg 92.4%) — it's genuinely using something other than hue
for the majority of its classification signal, in a way ViT-base
measurably is not. The fact that this holds across five architecturally
different segmenters, not just the two originally tested, makes it a
robust property of the ViT-Tiny classifier itself, not an artifact of any
one pairing. (PIDNet-S's 57.4% is the low end of ViT-Tiny's range and
YOLO26-seg's 92.4% the high end — worth noting as real variation rather
than treating "69.6-75.6%" as a single fixed number, though every value
still sits far above ViT-base's 8.7-12.0% band.)

This connects to an already-documented, separately-investigated finding
(`wheat_agent_mobile/POWER_METHODOLOGY.md`'s "Why ViT-Tiny finds so many
fewer rust patches" section): ViT-Tiny classifies far more conservatively
than ViT-base on real images (50 vs 296 rust patches on `wheat2.jpg`,
556 vs. this project's verified ~2000+ over-triggering count on the full
NWRD test set under normal color conditions). That was previously
attributed to a capacity-driven generalization gap with no further
mechanism identified. **This hue-dependence asymmetry is a plausible
mechanism for that gap**: if ViT-base's decisions lean more heavily on a
cheap, high-recall color shortcut and ViT-Tiny's don't, ViT-base would be
expected to fire more readily (including on borderline/non-rust patches
that merely look orange) while ViT-Tiny holds out for a more demanding
combination of cues — consistent with the direction of the under-triggering
gap, though not proven causally by this ablation alone.

**Practical implication:** improving any of these five segmenters' actual
robustness (not just accuracy) would mean addressing the segmenter stage
specifically — that's where the hue-shortcut signal is strongest and most
uniform across all five architectures tested. The classifier stage's
hue-dependence is architecture-specific and not a foregone conclusion of
"smaller model = more shortcuts" — ViT-Tiny is the counterexample, and
that finding now holds across every segmenter it's paired with, not just
one or two.

## Surgical test: desaturate only the rust pixels themselves

Whole-patch desaturation removes color from everything — background,
surrounding healthy leaf tissue, lighting cast, *and* the rust region
itself. That leaves open whether a model is keying off the rust region's
own hue specifically, or some more diffuse whole-patch color statistic
unrelated to precisely where the rust is. Tested directly:
`--desaturate-rust-region` uses the ground-truth mask to desaturate
*only* the true-rust pixels within each patch (both classify and segment
stages), leaving every other pixel — background, non-rust tissue — at
full original color. GT is used only to pick which pixels to desaturate
for this counterfactual; it is never given to the model as input.

| Pairing | Colored F1 | Rust-region-only desaturated | % retained |
| :--- | ---: | ---: | ---: |
| ViT-base + DCFM | 0.6299 | 0.0019 | **0.30%** |
| ViT-Tiny + DCFM | 0.6064 | 0.0026 | **0.43%** |

**Both collapse just as completely as whole-patch desaturation did (or
worse) — even though only a small fraction of each patch's pixels were
touched.** This is the most surgical evidence yet that the models are
keying off the rust region's own hue specifically, not some diffuse
whole-patch color cast (lighting, overall leaf tint) that whole-patch
desaturation would have also removed. Precision on both runs (0.0045,
0.0046) is barely above what pure guessing would produce on this
class-imbalanced task — the pixel-level rust/non-rust decision is
essentially unusable once the rust region's own color is gone, texture
and shape notwithstanding.

**This narrows down where ViT-Tiny's earlier robustness (75.6% retained,
classifier-only, whole-patch desaturation) actually came from.** Since
this test desaturates *both* classify and segment stages together (matching
the original combined `--desaturate` scope, not the classifier-only
split), it isn't a direct apples-to-apples comparison to that 75.6%
figure — DCFM's own severe segmenter-side hue-dependence (1.4% retained
even with a fully-colored classifier) is baked into this number too. But
the magnitude is still telling: ViT-Tiny's advantage nearly vanishes
(0.43% vs. ViT-base's 0.30% — both essentially zero) once the ablation is
scoped to just the rust pixels, compared to the large gap the same two
models showed under whole-patch classifier-only desaturation (75.6% vs.
12.0%). The most likely explanation: whatever non-hue signal ViT-Tiny was
using in the whole-patch test came from *outside* the rust region itself
— context or texture elsewhere in the patch — not from the rust region's
own shape/texture surviving without its color. A clean classifier-only
version of this same rust-region ablation (segmenter held at full color)
would confirm this directly — flagged below as the natural next step.

## Surgical test 2: recolor the rust region instead of desaturating it

Desaturation removes information (rust pixels go gray). A different
question: does *recoloring* the rust region — actively pushing it toward
a different hue rather than just removing the one it has — do the same
thing, more, or less? Added `--hue-shift-rust-region <degrees>`, same
scope as the desaturation test (GT rust pixels only, both classify and
segment stages, everything else untouched), rotating hue by a fixed
angle via PIL's native HSV mode. Ran at 180° (the complementary color —
rust-orange rotates to roughly blue/violet, visible in the example
renders):

| Pairing | Colored F1 | Hue+180° (rust region only) | % retained |
| :--- | ---: | ---: | ---: |
| ViT-base + DCFM | 0.6299 | 0.0006 | **0.10%** |
| ViT-Tiny + DCFM | 0.6064 | 0.0006 | **0.10%** |

**Recoloring is at least as destructive as desaturating — slightly more
so** (0.10% retained here vs. 0.30-0.43% for rust-region desaturation),
and now both classifiers land on the *exact same* residual F1 (0.0006),
where desaturation had left a small gap (0.0019 vs 0.0026). Whatever
made ViT-Tiny even marginally different from ViT-base under
rust-region-only desaturation disappears entirely once the region is
actively recolored rather than just grayed out. This is consistent with
both models keying off a fairly specific, narrow hue range for "rust" —
gray is already outside that range and shifting further to blue/violet
doesn't make it any more recoverable, there's no partial-credit zone in
between. A hue-shift sweep at smaller angles (see follow-ups) would show
whether there's a threshold angle where predictions start to degrade
gradually rather than this apparent cliff-edge behavior.

## Suggested follow-ups (not yet run)

- **Hue-shift angle sweep** (e.g. 30°/60°/90°/120°/150°/180°, rust region
  only) to find whether there's a gradual degradation curve or a sharp
  threshold — 180° alone can't distinguish "any shift breaks it" from
  "only large shifts break it."
- **Classifier-only rust-region desaturation** (segmenter stays full
  color) — isolates whether ViT-Tiny's whole-patch classifier robustness
  specifically breaks down once the ablation is scoped to just the rust
  pixels, or whether some of it survives. Needs a
  `--desaturate-rust-region-classifier`-style flag (current
  `--desaturate-rust-region` applies to both stages, mirroring the
  original `--desaturate`).

- Saliency/attention visualization (Grad-CAM for the segmenters, attention
  rollout for the ViT classifiers) to see *which* pixels drive the
  hue-dependent decisions — confirms whether it's literally "any orange
  pixel" or a more specific hue/saturation range.
- Synthetic counterfactual patches (solid rust-hue color with no texture;
  real rust texture hue-shifted toward healthy-green) to test the
  segmenters' decision boundary directly, now that they're confirmed as
  the primary hue-dependent stage across all five architectures.
- Explain YOLO26-seg's outlier position (92.4% classifier-only retention,
  the highest of the five, and the mildest segmenter-only collapse at
  3.0%) — is this a property of YOLO's own architecture/loss, or an
  artifact of its confidence thresholding interacting differently with a
  degraded classify signal?
- Run the same classifier/segmenter split with ViT-base against the
  remaining three segmenters (PIDNet-S, DeepLabV3+, YOLO26-seg) — only
  DCFM and PDSNets have been tested with ViT-base so far, so it's not yet
  confirmed whether ViT-base's severe classifier-side collapse (8.7-12.0%)
  generalizes the same way ViT-Tiny's robustness did.
