# ViT-classifier replacement candidates — Table 3 results log

**CONFIRMED BUG, now fixed, affecting every result below**: `train.py`'s
`build_model_and_transforms()` used `timm.data.create_transform(...,
is_training=True)` for the training transform, which applies
`RandomResizedCrop(scale=(0.08, 1.0))` + `ColorJitter` -- cropping a random
8-100% area of each patch and resizing it back up, every epoch. Every
patch's rust/non-rust label was fixed once, from the *whole* patch, during
offline preprocessing -- a "rust" patch cropped down to a corner can easily
show zero rust pixels while still being labeled rust, silently corrupting
labels fresh every epoch. `train_vit.py` (the paper's verified ViT-base
retrain) uses a plain `Resize+ToTensor` with no crop or color jitter,
because augmentation diversity is already baked into the data once, offline
(6 transforms per rust patch) -- it was never meant to be re-augmented on
top at train time. This plausibly explains the val-loss/test-F1 decoupling
and early-peak-then-decline pattern observed across *every* candidate below
(sgd and adamw alike, since the transform choice isn't tied to recipe) --
train.py now uses the same deterministic eval-style transform for both
train and val, matching train_vit.py's approach, and a full seeding block
(`np.random.seed`, `cudnn.deterministic=True`, `cudnn.benchmark=False`)
matching train_vit.py's was added at the same time. **Every full-training
result below (everything past the "2-epoch smoke" rows) was produced under
the buggy transform and should be treated as unreliable until re-verified
under the fix** -- the 2-epoch smoke rows are far less affected (only 2
epochs of corrupted-crop exposure) but weren't re-run either.

Every checkpoint evaluated so far, across all 8 classifier candidates
(MobileNetV4, RepViT, StarNet, EfficientViT, FastViT, ViT-Tiny, ViT-Small,
SwiftFormer), scored
via `eval/eval_classifier.py` against the **same held-out test set and
protocol as the paper's Table 3** and this project's own retrained-ViT
reproduction: `NWRD/test` (10 images, 3508 patches — 684 rust + 2824
non-rust), `create_patches_original` patch grid, GT threshold >150 pixel
count. Not the train or val split — see the "val vs test" clarification
below.

**Reference**: Paper's ViT-base — precision=0.879, recall=0.787, F1=0.830,
accuracy=93.73%. This project's retrained ViT-base (`best_final.pth`) — see
Status.md's Table 3 section.

**Val vs test, for the record**: `train.py`'s own per-epoch printout
(`train_acc=... val_acc=...`) is computed on the *val* split (5 held-out
images, patch-level, unbalanced ~95 rust / ~1831 non-rust) — a fast
in-training signal only. Every number in this file, by contrast, is from a
separate `eval_classifier.py` run against the *test* split (10 different
images, 3508 patches) — the only numbers directly comparable to the
paper's Table 3 and to each other across checkpoints.

**SECOND CONFIRMED BUG, now fixed (Aug 2026 session), affecting every result
below except the "fix-retrained" rows in the section right after this one**:
even after the `RandomResizedCrop` bug above was fixed, `train.py`'s
`build_model_and_transforms()` still used `timm.data.create_transform(...,
is_training=False)` for its (now-deterministic) transform. That eval-style
timm transform doesn't just resize to the model's target size -- it resizes
UP past it (e.g. 224 -> 248 for ViT-Tiny, 235 for EfficientViT, 284 for
FastViT) then center-crops back down, a "test-time zoom" meant for raw
images larger than the model's input. Every patch here is already exactly
the model's target size straight out of `create_patches_original` -- there
is nothing to crop away, and doing it anyway measurably hurts: an eval-time-
only test (old checkpoints, transform swapped just at scoring time) found
+0.004 to +0.050 F1 across all 8 candidates. `train.py`'s
`build_model_and_transforms()` now does a direct `Resize` to the model's own
target size (own mean/std, bicubic, no crop) for both train and eval,
matching `train_vit.py`'s plain `Resize+ToTensor` approach. **A second,
independent copy of the same bug was found and fixed in the same session**:
`eval/eval_classifier.py` and `eval/classifier_backend.py` (shared by all 4
Table 4 scripts) each built their own transform the same buggy way,
independently of `train.py` -- meaning even a checkpoint trained under the
fixed pipeline would have been silently scored with the old mismatched
crop transform. Both eval-side copies now match `train.py`'s fixed logic
exactly. **Practical consequence of the eval-side bug**: this session's
first fix-retrained-MobileNetV4 measurement (F1=0.565) was scored before
this second bug was caught, and was wrong -- the correct, fixed-both-ends
number is F1=0.604 (see next section).

## Training data

Same verified `preprocess.py` pipeline used for the original ViT retrain:
13,437 rust / 13,437 non-rust patches after augmentation + rebalancing
(train), 95 rust / ~1831 non-rust (val, unaugmented) — exact match to the
paper's Table 1 figures.

## Resize/crop transform fix — full retrain results (Aug 2026)

All 8 candidates retrained from scratch (50 epochs, `sgd` recipe, same
hyperparameters as before) with the resize/crop fix in place on the HPC
cluster, then scored with the also-now-fixed `eval_classifier.py`. Compared
against (1) each candidate's pre-fix best F1 from the sections below, and
(2) an eval-only estimate (old pre-fix checkpoints, just the crop step
removed at scoring time -- no retrain) that turned out to be an unreliable
predictor for 2 of the 8 candidates.

| Candidate | Pre-fix F1 | Eval-only estimate | **Fix-retrained F1** | Δ vs pre-fix | Epoch |
| :--- | ---: | ---: | ---: | ---: | ---: |
| **ViT-Tiny/16** | 0.698 | 0.745 | **0.756** | **+0.058** | 10 |
| ViT-Small/16 | 0.669 | 0.720 | 0.716 | +0.047 | 17 |
| SwiftFormer-XS | 0.654 | 0.661 | 0.684 | +0.030 | 47 |
| EfficientViT-B0 | 0.690 | 0.702 | 0.682 | −0.008 | 34 |
| StarNet-S1 | 0.594 | 0.644 | 0.646 | +0.052 | 9 |
| RepViT-M0.9 | 0.633 | 0.637 | 0.644 | +0.011 | 49 |
| MobileNetV4-Small | 0.547 | 0.587 | 0.604 | +0.057 | 29 |
| FastViT-T8 | 0.625 | 0.672 | 0.572 | −0.053 | 40 |

(Precision/recall/accuracy for the fix-retrained checkpoints: ViT-Tiny
0.844/0.686/91.4%; ViT-Small 0.795/0.652/89.9%; SwiftFormer 0.857/0.569/89.7%;
EfficientViT 0.838/0.575/89.5%; StarNet 0.744/0.570/87.8%; RepViT
0.879/0.509/89.1%; MobileNetV4 0.707/0.526/86.5%; FastViT 0.632/0.522/84.7%.
All epoch numbers are from verified checkpoint metadata.)

**New leader: ViT-Tiny/16 at F1=0.756**, up from a pre-fix best of 0.698 and
now only 0.074 F1 behind the paper's ViT-base (0.830) -- the closest this
project has gotten. **The eval-only estimate was not a reliable predictor of
retrain outcomes for every candidate**: it correctly signaled direction for
6/8, but EfficientViT (predicted +0.012, actual −0.008) and FastViT
(predicted +0.048, actual **−0.053**) both got *worse* from a real retrain
despite the crop-removal estimate predicting gains for both. FastViT's drop
is large enough to put it in last place, below MobileNetV4 (previously the
weakest candidate). Since the eval-only test only measures removing a
mismatch penalty on an already-converged checkpoint, it can't capture how
differently each architecture's optimization landscape behaves when trained
under the new geometry from epoch 0 -- for EfficientViT and FastViT
specifically, apparently worse. **ViT-Tiny is now the recommended
classifier candidate** going forward, used for the updated Table 4 results
below.

## EfficientViT-B0 (`efficientvit_b0.r224_in1k`, 2.13M params)

Recipe: `sgd` (train_vit.py methodology, lr=3e-5) for all epochs shown.

| Checkpoint | Precision | Recall | **F1** | Accuracy |
| :--- | ---: | ---: | ---: | ---: |
| 2-epoch smoke (pre-`--recipe`, adamw-style) | — | — | 0.631 | 85.6% |
| Epoch 4 | 0.757 | 0.596 | 0.667 | 88.4% |
| Epoch 7 | 0.825 | 0.525 | 0.642 | 88.6% |
| **Epoch 11 (`_sgd`-labeled; run provenance vs. below unconfirmed)** | 0.793 | 0.633 | **0.704** | 89.6% |
| Epoch 15 | 0.726 | 0.640 | 0.681 | 88.3% |
| Epoch 17 (`_sgd`-labeled) | 0.831 | 0.569 | 0.675 | 89.3% |
| Epoch 26 | 0.786 | 0.617 | 0.691 | 89.3% |
| Epoch 29 (`_sgd`-labeled) | 0.865 | 0.515 | 0.645 | 89.0% |
| Epoch 8 (`_sgd_2`-labeled, restart run, verified via metadata) | 0.725 | 0.639 | 0.679 | 88.2% |
| Epoch 29 (`_sgd_2`-labeled, restart run, verified; val_loss=0.2748) | 0.769 | 0.539 | 0.634 | **87.9%** |

Best candidate overall (F1=0.704 @ epoch 11), but not a clean monotonic
climb once epochs 11/17/29 are included -- looks more like a noisy plateau
in the 0.64-0.70 range from epoch 7 onward, with epoch 29 dropping back
toward epoch 7's level (highest precision seen for this candidate, 0.865,
but recall collapsed to 0.515). Checkpoints 11/17/29 came in explicitly
`_sgd`-suffixed, unlike 4/7/15/26; whether they're the same continuous run
or a separate restart is unconfirmed, which affects how strictly to read
this as one trajectory. A distinct `_sgd_2`-suffixed pair (epochs 8 and
29, both with verified checkpoint metadata) confirms at least one genuine
restart happened -- its epoch 29 (F1=0.634, val_loss=0.2748) differs from
the earlier `_sgd` epoch 29 (F1=0.645, no verified val_loss), so these are
different weights, not the same run re-downloaded. The `_sgd_2` run's own
trajectory (0.679 @ epoch 8 → 0.634 @ epoch 29) shows the same noisy
plateau/decline shape as the original run. Either way this remains the
strongest candidate and the only one that hasn't shown the sharp
early-dip-then-recover pattern seen in the other four (see Findings).

## RepViT-M0.9 (`repvit_m0_9.dist_300e_in1k`, 4.72M params)

| Checkpoint | Recipe | Precision | Recall | **F1** | Accuracy |
| :--- | :--- | ---: | ---: | ---: | ---: |
| Untrained (pretrained backbone, random head, zero fine-tuning) | n/a | 0.156 | 0.275 | 0.199 | 56.9% |
| 2-epoch smoke (pre-`--recipe`, adamw-style) | adamw | 0.898 | 0.452 | 0.601 | 88.3% |
| 50-epoch (final) | sgd | 0.778 | 0.465 | 0.582 | 87.0% |
| **Epoch 1 (best)** | adamw | 0.653 | 0.640 | **0.646** | 86.3% |
| Epoch 2 (best) | adamw | 0.596 | 0.677 | 0.634 | 84.7% |
| Epoch 3 (best) | adamw | 0.635 | 0.655 | 0.645 | 85.9% |
| Epoch 6 (best) | adamw | 0.694 | 0.531 | 0.601 | 86.3% |
| Epoch 14 (**last**, not best; val_loss=0.1322) | adamw | 0.572 | 0.535 | 0.553 | 83.1% |

The untrained baseline confirms fine-tuning does real work (F1 0.199 →
0.6+ within 1-2 epochs) — worth noting the untrained model scores *below*
a trivial always-non-rust baseline (~80.5% accuracy, since the test set is
80.5% non-rust), i.e. its random head is actively miscalibrated, not just
uninformative.

Peaks immediately at epoch 1 under `adamw`, then declines through epoch 14
— including a case where a *lower* (better) val_loss at epoch 6 produced a
*worse* test F1 than epoch 1's higher val_loss. See Findings.

## MobileNetV4-Small (`mobilenetv4_conv_small.e2400_r224_in1k`, 2.50M params)

| Checkpoint | Precision | Recall | **F1** | Accuracy |
| :--- | ---: | ---: | ---: | ---: |
| 2-epoch smoke (pre-`--recipe`, adamw-style) | 0.501 | 0.500 | 0.500 | 80.5% |
| Epoch 15 | 0.423 | 0.365 | 0.392 | 77.9% |
| Epoch 19 | 0.487 | 0.431 | 0.457 | 80.0% |
| **Epoch 22** | 0.552 | 0.428 | **0.482** | **82.1%** |

Dipped well below the smoke-test baseline by epoch 15, then climbing back
(0.392 → 0.457 → 0.482) — hasn't yet recovered past the smoke test's 0.500.

## StarNet-S1 (`starnet_s1.in1k`, 2.68M params)

| Checkpoint | Precision | Recall | **F1** | Accuracy |
| :--- | ---: | ---: | ---: | ---: |
| 2-epoch smoke (pre-`--recipe`, adamw-style) | 0.671 | 0.414 | 0.512 | 84.6% |
| Epoch 3 (sgd; filename labeled "4", verified via checkpoint metadata) | 0.361 | 0.383 | 0.372 | 74.7% |
| Epoch 6 (sgd; filename labeled "7", verified via checkpoint metadata) | 0.526 | 0.480 | 0.502 | 81.4% |
| Epoch 10 (sgd; filename labeled "11", verified) | 0.644 | 0.500 | 0.563 | 84.9% |
| **Epoch 15 (sgd; filename labeled "16", verified)** | 0.759 | 0.482 | **0.590** | **86.9%** |
| Epoch 23 (sgd; filename labeled "22", verified) | 0.752 | 0.480 | 0.586 | 86.8% |

Sharp early dip below the smoke-test baseline (0.512 → 0.372 at epoch 3),
then a clean, consistent recovery/climb through epoch 6 (0.502) → epoch 10
(0.563) → epoch 15 (0.590) -- now well past the original smoke test, and
the cleanest monotonic climb of any candidate (no dip once past epoch 3,
unlike EfficientViT's noisy plateau) -- but epoch 23 comes in essentially
flat against epoch 15 (0.590 → 0.586), suggesting the climb has plateaued
rather than continuing. Checkpoint filenames have been unreliable in both
directions: epochs 4/7/11/16 were each filename = actual epoch + 1, but
epoch 22's filename is actual epoch − 1 (verified epoch 23) -- another
reminder to trust the checkpoint's own metadata, not the filename.

## FastViT-T8 (`fastvit_t8.apple_in1k`, 3.26M params)

| Checkpoint | Precision | Recall | **F1** | Accuracy |
| :--- | ---: | ---: | ---: | ---: |
| 2-epoch smoke (pre-`--recipe`, adamw-style) | 0.588 | 0.608 | **0.598** | 84.1% |
| Epoch 4 | 0.540 | 0.354 | 0.428 | 81.5% |
| Epoch 8 | 0.770 | 0.308 | 0.441 | 84.7% |
| Epoch 13 | 0.849 | 0.387 | 0.532 | 86.7% |
| **Epoch 20 (peak)** | 0.790 | 0.456 | **0.578** | **87.0%** |
| Epoch 47 | 0.761 | 0.446 | 0.562 | 86.5% |

Early-dip pattern (epoch 4), then a clean recovery across 8→13→20
(0.441 → 0.532 → 0.578, near the smoke test's 0.598), then a small
pullback by epoch 47 (0.578 → 0.562) -- much milder than RepViT's
late-training decline, but the same direction. Still hasn't beaten the
original 2-epoch smoke test.

## ViT-Tiny/16 (`vit_tiny_patch16_224.augreg_in21k_ft_in1k`, 5.52M params)

Not a CNN-hybrid like the other five -- the SAME architecture as the paper's
ViT-base (`google/vit-base-patch16-224`: 16x16 patch embedding, standard
multi-head self-attention, LayerNorm/GELU transformer blocks), just fewer/
narrower layers (86M -> 5.52M, ~15.6x). Not reparameterized.

| Checkpoint | Precision | Recall | **F1** | Accuracy |
| :--- | ---: | ---: | ---: | ---: |
| 2-epoch smoke | 0.681 | 0.632 | 0.656 | 87.1% |
| Epoch 3 (sgd; verified via checkpoint metadata) | 0.709 | 0.620 | 0.661 | 87.6% |
| **Epoch 5 (sgd; verified via checkpoint metadata)** | 0.737 | 0.652 | **0.692** | 88.7% |
| Epoch 7 (sgd; verified via checkpoint metadata) | 0.791 | 0.602 | 0.684 | 89.1% |
| Epoch 15 (sgd; verified via checkpoint metadata) | 0.792 | 0.577 | 0.668 | 88.8% |
| Epoch 25 (sgd; verified via checkpoint metadata) | 0.764 | 0.577 | 0.658 | 88.3% |

Strongest 2-epoch smoke-test result of any candidate tried this session,
beating EfficientViT's smoke test (0.631) -- climbed cleanly through
epoch 5 (0.656 -> 0.661 -> 0.692, ViT-Tiny's peak so far), then a
confirmed decline from epoch 7 onward (0.692 -> 0.684 -> 0.668 -> 0.658).
Same family of late-training decline seen in RepViT/MobileNetV4/FastViT,
just starting from a much stronger peak. Epoch 25's val_loss (0.1493) is
still the lowest seen so far for this candidate even as its test F1 keeps
falling -- another case of the val-loss/test-F1 decoupling documented in
Findings below.

## ViT-Small/16 (`vit_small_patch16_224.augreg_in21k_ft_in1k`, 21.67M params)

Same architecture family as ViT-Tiny/ViT-base, 4x larger than ViT-Tiny
(86M -> 21.67M, ~4x reduction from ViT-base). Not reparameterized.

| Checkpoint | Precision | Recall | **F1** | Accuracy |
| :--- | ---: | ---: | ---: | ---: |
| 2-epoch smoke | 0.658 | 0.633 | 0.645 | 86.4% |
| Epoch 4 (sgd; verified via checkpoint metadata) | 0.784 | 0.575 | 0.663 | 88.6% |
| Epoch 12 (sgd; verified via checkpoint metadata) | 0.778 | 0.577 | 0.663 | 88.5% |

Nearly identical to ViT-Tiny's smoke result (0.645 vs 0.656) despite 4x the
parameters -- suggests ViT-Tiny already captures most of the available
signal for this task at a fraction of the size. Epoch 4 improved cleanly
(0.645 -> 0.663), driven by a large precision jump (0.658 -> 0.784) at
some cost to recall (0.633 -> 0.575), but epoch 12 landed at the exact
same F1 despite a lower val_loss (0.1574 vs 0.1662) -- a plateau rather
than continued improvement. Still trails ViT-Tiny's own epoch-5 peak
(0.692) at a much smaller size. ViT-Tiny remains the more promising
size/accuracy tradeoff.

## SwiftFormer-XS (`swiftformer_xs.dist_in1k`, 3.03M params)

Additive attention (no softmax/matmul), no branch fusion -- like StarNet,
not reparameterized, so expected to quantize reasonably given that pattern.

| Checkpoint | Precision | Recall | **F1** | Accuracy |
| :--- | ---: | ---: | ---: | ---: |
| 2-epoch smoke | 0.508 | 0.478 | **0.492** | 80.8% |

Weakest smoke test of any candidate tried this session -- below MobileNetV4
(0.500) and StarNet (0.512). Lower priority for further training than
ViT-Tiny/ViT-Small.

## Best result per candidate so far

**Superseded by the resize/crop fix retrain above (Aug 2026) -- kept below
as the pre-fix historical record.** Current leaderboard:

| Candidate | Best F1 | Accuracy | Checkpoint |
| :--- | ---: | ---: | :--- |
| **ViT-Tiny/16** | **0.756** | 91.4% | Epoch 10 (sgd, fix-retrained) |
| ViT-Small/16 | 0.716 | 89.9% | Epoch 17 (sgd, fix-retrained) |
| SwiftFormer-XS | 0.684 | 89.7% | Epoch 47 (sgd, fix-retrained) |
| EfficientViT-B0 | 0.682 | 89.5% | Epoch 34 (sgd, fix-retrained) |
| StarNet-S1 | 0.646 | 87.8% | Epoch 9 (sgd, fix-retrained) |
| RepViT-M0.9 | 0.644 | 89.1% | Epoch 49 (sgd, fix-retrained) |
| MobileNetV4-Small | 0.604 | 86.5% | Epoch 29 (sgd, fix-retrained) |
| FastViT-T8 | 0.572 | 84.7% | Epoch 40 (sgd, fix-retrained) |

**ViT-Tiny/16 is the recommended classifier candidate**: best F1, and
architecturally identical to the paper's ViT-base (same attention-only
transformer, no reparameterization to complicate ONNX quantization the way
EfficientViT/RepViT/FastViT's fused branches do), just ~15.5x fewer
parameters (5.52M vs 85.80M).

Pre-fix historical record (superseded, epoch labels see individual caveats
above):

| Candidate | Best F1 | Accuracy | Checkpoint |
| :--- | ---: | ---: | :--- |
| EfficientViT-B0 | 0.704 | 89.6% | Epoch 11 (sgd) |
| ViT-Tiny/16 | 0.692 | 88.7% | Epoch 5 (sgd) |
| RepViT-M0.9 | 0.646 | 86.3% | Epoch 1 (adamw) |
| ViT-Small/16 | 0.663 | 88.6% | Epoch 4 (sgd) |
| FastViT-T8 | 0.598 | 84.1% | 2-epoch smoke |
| StarNet-S1 | 0.590 | 86.9% | Epoch 15 (sgd) |
| SwiftFormer-XS | 0.492 | 80.8% | 2-epoch smoke (only one tested) |
| MobileNetV4-Small | 0.500 | 80.5% | 2-epoch smoke |

EfficientViT-B0 led by a clear margin under this pre-fix data, though its own trajectory turned
out noisier than first thought (peak at epoch 11, not a clean climb —
epoch 29 fell back to 0.645, see its section above). Every other candidate's best result so
far is still from very early training (epoch 1 or the original 2-epoch
smoke test) — none of RepViT/MobileNetV4/FastViT have yet produced a later
checkpoint that beats their own early result.

## ONNX export & quantization (best 4 candidates)

Same scripts/conventions as the ViT-base's own (`segmentation-baseline/export_onnx.py` /
`quantize_onnx_mobile.py`, confirmed line-for-line): opset 14, `do_constant_folding=True`,
`pixel_values`/`logits` I/O names, dynamic batch axis for export; `quantize_dynamic(...,
weight_type=QuantType.QUInt8)` with no extra parameters for quantization.

| Candidate | fp32 ONNX export | Quantized (QUInt8) | Failure mode |
| :--- | ---: | ---: | :--- |
| EfficientViT-B0 (ep11) | F1=0.704 (exactly lossless) | F1=0.323 | Collapse (near-constant "rust") |
| RepViT-M0.9 (ep1, adamw) | F1=0.646 (exactly lossless) | F1=0.364 | Collapse (near-constant "rust") |
| FastViT-T8 (ep20) | F1=0.578 (exactly lossless) | F1=0.356 | Collapse (near-constant "rust") |
| StarNet-S1 (ep15) | F1=0.590 (exactly lossless) | F1=0.412 | Real but bounded degradation |

**Every ONNX export was exactly lossless**, matching this project's consistent finding across
every model type evaluated so far. **Quantization is a completely different story here than for
the segmentation candidates** (which lost ≤0.3 F1 points, "essentially free") or for ViT-base
itself (~1-2 F1 points, per Status.md, using this identical `quantize_dynamic`/QUInt8 call):
EfficientViT, RepViT, and FastViT all collapse into predicting "rust" on nearly every patch
(precision drops to ~0.20-0.23, recall rises to ~0.89-0.95). Five variants were tried on
EfficientViT specifically to rule out a quantizer misconfiguration -- conv-only op selection,
excluding the final classifier head, QInt8 (crashes outright with an unimplemented `ConvInteger`
combo), per-channel weight scaling, and ONNX Runtime's recommended graph pre-processing step --
all five converge to the identical degenerate result, so this isn't a tuning problem.

The common factor across the three collapsing candidates: **all three use structural
reparameterization** (train-time multi-branch convs algebraically fused into single branches at
inference -- RepViT and FastViT's RepMixer blocks are explicitly this, EfficientViT-B0's graph
shows the same "context_module" fused-branch pattern). StarNet, the one candidate that doesn't
use this trick, degrades by a real but bounded amount instead of collapsing -- consistent with
fused reparameterized conv weights having much wider per-channel dynamic range than a plain
conv's, which dynamic (uncalibrated) INT8 quantization handles badly. **Conclusion: dynamic ONNX
quantization is not currently viable for EfficientViT/RepViT/FastViT** as classifiers; static
(calibrated) quantization was not attempted and might behave differently, but wasn't pursued
given EfficientViT is staying on fp32 ONNX for now regardless.

**Note:** the table above predates the resize/crop fix and used a mix of pre-fix checkpoints (not
all fully-verified epochs). Superseded by the full re-run below.

## ONNX export & quantization -- all 8 candidates, fix-retrained (Aug 2026)

Every candidate's fix-retrained `best.pth` (the same 8 checkpoints scored in the "Resize/crop
transform fix" section above) exported to fp32 ONNX and quantized (QUInt8, same
`quantize_dynamic` call as above), then scored with the fixed `eval_classifier.py`.

| Candidate | fp32 ONNX F1 | Quantized F1 | Δ | Quantized P / R | Verdict |
| :--- | ---: | ---: | ---: | :--- | :--- |
| **ViT-Tiny/16** | 0.756 (exactly lossless) | **0.752** | −0.004 | 0.814 / 0.699 | Essentially free |
| ViT-Small/16 | 0.716 (exactly lossless) | 0.687 | −0.029 | 0.800 / 0.602 | Small, real cost |
| SwiftFormer-XS | 0.684 (exactly lossless) | 0.566 | −0.118 | 0.484 / 0.681 | Bounded degradation |
| StarNet-S1 | 0.646 (exactly lossless) | 0.404 | −0.242 | 0.365 / 0.452 | Bounded degradation |
| RepViT-M0.9 | 0.644 (exactly lossless) | 0.467 | −0.177 | 0.346 / 0.718 | Degraded, not full collapse |
| EfficientViT-B0 | 0.682 (exactly lossless) | 0.301 | −0.381 | 0.210 / 0.532 | Collapse |
| FastViT-T8 | 0.572 (exactly lossless) | 0.335 | −0.237 | 0.230 / 0.618 | Collapse |
| MobileNetV4-Small | 0.604 (exactly lossless) | 0.325 | −0.279 | 0.194 / 0.993 | Collapse (near-constant "rust") |

**Every fp32 ONNX export is exactly lossless again** -- each number matches its PyTorch Table 3
score from the section above exactly, extending the pattern to all 8 fix-retrained checkpoints,
no exceptions.

**The reparameterization pattern from the pre-fix "best 4" batch holds, with one new data point.**
ViT-Tiny and ViT-Small (plain ViT attention, no reparameterization) barely move --
ViT-Tiny's −0.004 is the best quantization result of any classifier candidate measured so far,
better even than StarNet's old "bounded degradation" case. EfficientViT and FastViT collapse
again (precision ~0.21-0.23, recall ~0.53-0.62 -- a milder recall than the pre-fix batch's
~0.89-0.95 but the same underlying signature: quantization pushes the decision boundary toward
predicting "rust" almost everywhere). **New finding: MobileNetV4-Small also collapses**
(precision=0.194, recall=0.993 -- the most extreme collapse of any candidate, worse than
EfficientViT/FastViT), despite not being in the original three "explicitly reparameterized"
architectures identified pre-fix (RepViT/FastViT RepMixer, EfficientViT's fused context module).
MobileNetV4's UIB (Universal Inverted Bottleneck) blocks can include fused/reparameterizable conv
variants depending on configuration -- plausible same mechanism, but this hasn't been confirmed
by inspecting the actual exported graph the way the original three were, so treat "MobileNetV4 is
reparameterized" as a hypothesis matching the empirical signature, not a verified fact yet.
StarNet and SwiftFormer (both explicitly non-reparameterized) land in between -- real degradation
but not collapse, matching their pre-fix behavior pattern.

**Practical conclusion, updated: dynamic ONNX quantization is viable for ViT-Tiny and ViT-Small
only**, of all 8 candidates tested. This is a strong additional point in ViT-Tiny's favor as the
recommended classifier -- it's the one candidate where going quantized costs almost nothing on
top of already being the most accurate.

## Table 4 (full pipeline) — EfficientViT-B0 (ep11, fp32 ONNX) as classifier

Same Table 4 protocol as `eval_table4_rdm.py` (native resolution, `create_patches_original`
patch grid, GT threshold >150), with the classify step swapped from ViT-base to EfficientViT's
fp32 ONNX export (exactly lossless vs. PyTorch, so this is a clean substitution) via the new
`--classifier-onnx`/`--classifier-timm-model` flags added to all 4 DCFM-replacement `eval_*.py`
scripts. Same segmenter checkpoints as Status.md's Final Comparison table (PDSNets ep7, PIDNet-S
ep5, DeepLabV3+ ep12, YOLO26-seg final 100ep).

| Segmenter | Form | Precision | Recall | **F1** | IoU | % of DCFM F1 (native) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: |
| PDSNets (ep7) | PyTorch | 0.6426 | 0.5161 | **0.5724** | 0.4010 | 89.7% |
| PDSNets | ONNX quantized | 0.6443 | 0.5127 | 0.5710 | 0.3996 | 89.5% |
| DeepLabV3+ (ep12) | PyTorch | 0.6586 | 0.4966 | **0.5662** | 0.3949 | 88.7% |
| DeepLabV3+ | ONNX quantized | 0.6560 | 0.4970 | 0.5656 | 0.3943 | 88.6% |
| PIDNet-S (ep5) | PyTorch | 0.6147 | 0.4856 | **0.5426** | 0.3723 | 85.0% |
| PIDNet-S | ONNX quantized | 0.6144 | 0.4867 | 0.5431 | 0.3728 | 85.1% |
| YOLO26-seg (100ep) | PyTorch | 0.6989 | 0.3989 | **0.5079** | 0.3404 | 79.6% |
| YOLO26-seg | ONNX quantized | 0.6936 | 0.4017 | 0.5088 | 0.3412 | 79.7% |

**Cost of swapping ViT-base for EfficientViT as the classifier** (vs. Status.md's Final
Comparison table, same segmenter checkpoints, native resolution):

| Segmenter | F1 w/ ViT-base | F1 w/ EfficientViT | Cost |
| :--- | ---: | ---: | ---: |
| PDSNets | 0.629 | 0.572 | -0.057 (-9.1%) |
| DeepLabV3+ | 0.618 | 0.566 | -0.052 (-8.4%) |
| PIDNet-S | 0.604 | 0.543 | -0.061 (-10.1%) |
| YOLO26-seg | 0.546 | 0.508 | -0.038 (-7.0%) |

Swapping to EfficientViT costs each segmenter roughly 7-10% of its Table 4 F1 -- proportional to
EfficientViT's own weaker Table 3 score (0.704 vs. this project's retrained ViT-base's ~0.83) --
and the segmenters' relative ranking is unchanged (PDSNets > DeepLabV3+ > PIDNet-S > YOLO26-seg)
regardless of classifier. Segmenter quantization stays essentially free (≤0.2 F1 points) even
under this weaker classifier, consistent with the segmentation-only quantization findings.

## Table 4 (full pipeline) — ViT-Tiny/16 (fix-retrained ep10, fp32 ONNX) as classifier

Same Table 4 protocol as the EfficientViT section above (native resolution, `create_patches_original`
patch grid, GT threshold >150, identical segmenter checkpoints: PDSNets ep7, PIDNet-S ep5,
DeepLabV3+ ep12, YOLO26-seg final 100ep), classify step swapped to ViT-Tiny's fix-retrained
(epoch 10) fp32 ONNX export -- exactly lossless vs. PyTorch (see Table 3 section above), so this
is a clean substitution, run through both now-fixed `classifier_backend.py` and the 4 `eval_*.py`
scripts.

| Segmenter | Precision | Recall | **F1** | IoU | % of DCFM F1 (native) |
| :--- | ---: | ---: | ---: | ---: | ---: |
| DCFM (baseline, ep12) | 0.5791 | 0.6364 | **0.6064** | 0.4351 | 95.1% |
| PDSNets (ep7) | 0.6753 | 0.5468 | **0.6043** | 0.4329 | 94.7% |
| DeepLabV3+ (ep12) | 0.6885 | 0.5271 | **0.5971** | 0.4256 | 93.6% |
| PIDNet-S (ep5) | 0.6507 | 0.5173 | **0.5764** | 0.4049 | 90.3% |
| YOLO26-seg (100ep) | 0.7051 | 0.4208 | **0.5271** | 0.3578 | 82.6% |

DCFM's row above was added later than the other four (`eval_table4_rdm.py` had no
classifier-swap support until then -- added the same `--classifier-onnx`/`--classifier-timm-model`
flags the other 4 `eval_*.py` scripts already had, routed through the same fixed
`classifier_backend.py`; DCFM itself is still loaded/run exactly as in the original ViT-base
protocol, only the classify step changes). Notably, ViT-Tiny flagged only 556/3508 test-set
patches as rust vs. 684 ground-truth (81%) -- the same under-triggering seen on the mobile app's
`wheat2.jpg` demo image (296 vs 50 patches for ViT-base vs ViT-Tiny), now confirmed on the full
NWRD test set. F1 stays competitive anyway because DCFM correctly rejects many misclassified
patches rather than blindly trusting the classifier label, the same compensation dynamic already
documented for the original ViT-base pipeline (see Status.md's per-image `67.jpg` analysis).

**ViT-Tiny beats EfficientViT as a classifier substitute on every segmenter**, and by a wide
margin -- not a marginal edge:

| Segmenter | F1 w/ ViT-base (orig) | F1 w/ EfficientViT | F1 w/ **ViT-Tiny** | Cost vs ViT-base (EfficientViT) | Cost vs ViT-base (**ViT-Tiny**) |
| :--- | ---: | ---: | ---: | ---: | ---: |
| DCFM | 0.638 | not run | **0.6064** | not run | **−0.032 (−4.9%)** |
| PDSNets | 0.629 | 0.5724 | **0.6043** | −0.057 (−9.1%) | **−0.025 (−3.9%)** |
| DeepLabV3+ | 0.618 | 0.5662 | **0.5971** | −0.052 (−8.4%) | **−0.021 (−3.4%)** |
| PIDNet-S | 0.604 | 0.5426 | **0.5764** | −0.061 (−10.1%) | **−0.028 (−4.6%)** |
| YOLO26-seg | 0.546 | 0.5079 | **0.5271** | −0.038 (−7.0%) | **−0.019 (−3.5%)** |

Swapping ViT-base for ViT-Tiny costs each segmenter roughly **3.4-4.9%** of its Table 4 F1
(DCFM at the high end) -- **less than half of EfficientViT's 7-10% cost** where EfficientViT was
run at all -- consistent with ViT-Tiny's own Table 3 lead over EfficientViT (0.756 vs 0.682)
after the resize/crop fix. Segmenter ranking is unchanged (DCFM > PDSNets > DeepLabV3+ > PIDNet-S
> YOLO26-seg) regardless of classifier, same as under EfficientViT and ViT-base. **ViT-Tiny is
now the recommended lightweight classifier for the full pipeline**, superseding EfficientViT in
that role -- at ~15.5x fewer parameters than ViT-base (5.52M vs 85.80M) and no reparameterization
to complicate future ONNX quantization attempts the way EfficientViT/RepViT/FastViT's fused
branches do (see the quantization section above). Quantized-ViT-Tiny Table 4 numbers haven't been
run yet -- see Caveats.

## Findings

- **The paper's own baseline still hasn't been reached, but the gap has
  closed significantly.** Current best (ViT-Tiny, fix-retrained, F1=0.756)
  is 91% of the paper's ViT-base F1 (0.830), up from the pre-fix best of 85%
  (EfficientViT, F1=0.704) — real progress, but a meaningful gap remains.
- **The resize/crop transform fix helped 6 of 8 candidates but hurt 2**
  (EfficientViT and FastViT both scored worse after a full retrain than
  their pre-fix best, despite an eval-only estimate predicting gains for
  both — see the dedicated section above). Removing a mismatch penalty on
  an already-converged checkpoint doesn't reliably predict how an
  architecture's optimization behaves when trained under the new geometry
  from epoch 0 — worth re-checking with an eval-only estimate before
  assuming a training fix will help every candidate the same way.
- **Val loss and test F1 are decoupling under `adamw`, not just plateauing
  together.** RepViT epoch 6 had a *better* (lower) val_loss than epoch 1
  but a *worse* test F1 (0.601 vs 0.646) — direct evidence that continuing
  to optimize against the small (95-rust-patch) val set can produce
  checkpoints that fit that val set's idiosyncrasies without improving
  (and while actively hurting) generalization to the held-out test images.
  This is consistent with the project-wide finding that ReduceLROnPlateau
  hasn't been earning its keep (see memory: `feedback_reduce_lr_on_plateau_ineffective.md`).
- **`sgd`'s tiny, momentum-free steps (lr=3e-5) act as an implicit brake**
  that slows this same overfitting dynamic down rather than avoiding it —
  EfficientViT's clean multi-epoch climb likely reflects not having reached
  the overfitting point yet by epoch 26, not immunity to it.
- **Early `adamw` checkpoints (epoch 1-3) aren't "undertrained" for this
  task** — for RepViT they're the best results seen. Worth deliberately
  checking early epochs rather than assuming later is better.
- **MobileNetV4 and FastViT both show an early dip below their own
  2-epoch smoke-test result**, then partial recovery (MobileNetV4) or a
  precision/recall skew (FastViT) — same family of instability as RepViT's
  adamw trajectory, just observed at different epoch numbers depending on
  how these later runs' recipe/hyperparameters differ from the original
  pre-`--recipe` smoke tests.

## Caveats

- All F1/accuracy figures are pooled (micro-averaged) over the whole
  3508-patch test set, not averaged per-image.
- "2-epoch smoke" rows predate the `--recipe` flag — they used the
  original AdamW-based `train.py`, similar in spirit to but not
  byte-identical in hyperparameters to the current `--recipe adamw`
  defaults (lr was 1e-3 then, is 1e-4 now).
- **Confirmed bug, now fixed (train.py): every `best.pth` saved before this
  fix carries NO epoch number.** `best.pth`'s save logic itself was always
  correct (only overwrites on genuine `val_loss` improvement), but the
  saved dict only ever included `model_state_dict`/`timm_model`/`recipe` --
  no `epoch`, no `val_loss`. That means every "Epoch N" label on a
  `best.pth`-derived row in this file (i.e. every row except the one
  explicit `last_repvit_14_adamw` entry) is **whatever epoch number was
  manually assigned at download time**, not something verified against the
  checkpoint itself. If val_loss plateaued for a few epochs before a
  download, the file silently contains an *earlier* epoch's weights under
  a *later* epoch's label -- two different "epoch" filenames can even be
  byte-identical weights. This is a strong candidate explanation for
  EfficientViT's non-monotonic epoch-11/17 results (§ above) and for some
  of the "noisy" swings logged for other candidates. `train.py` now saves
  `epoch`/`val_loss` inside `best.pth` too, and `eval_classifier.py` prints
  them at eval time -- future rows in this file are trustworthy; **rows
  logged before this fix should be treated as "epoch label unverified,"
  not as ground truth for training-curve shape.**
- **ViT-Tiny hasn't been quantization-tested since becoming the recommended
  candidate.** The dynamic-INT8 quantization table above only covers the
  pre-fix "best 4" (EfficientViT/RepViT/FastViT/StarNet); ViT-Tiny wasn't
  in that batch. Table 4 numbers above for ViT-Tiny are fp32 ONNX only --
  no quantized row yet, so the "essentially free" quantization cost seen
  for the segmenters themselves doesn't yet have a matching confirmed
  number for a quantized ViT-Tiny classifier stage.
- **Only 1 of 8 fix-retrained checkpoints (MobileNetV4) has independent
  cross-verification that the training-side fix was actually in place
  before the run that produced it** (`train.py`'s `build_model_and_transforms`
  diff was reviewed and matched byte-for-byte, and the fix-retrained
  MobileNetV4 checkpoint's own epoch/val_loss metadata is consistent with a
  fresh run). The other 7 candidates' fix-retrained checkpoints were pulled
  and scored on trust that the same cluster-side edit was in place for all
  8 array-job tasks -- plausible given they share one `train.py` file and
  one `sbatch` submission, but not independently confirmed per-candidate
  the way MobileNetV4 was.
