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

## Training data

Same verified `preprocess.py` pipeline used for the original ViT retrain:
13,437 rust / 13,437 non-rust patches after augmentation + rebalancing
(train), 95 rust / ~1831 non-rust (val, unaugmented) — exact match to the
paper's Table 1 figures.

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

| Candidate | Best F1 | Accuracy | Checkpoint |
| :--- | ---: | ---: | :--- |
| **EfficientViT-B0** | **0.704** | 89.6% | Epoch 11 (sgd) |
| ViT-Tiny/16 | 0.692 | 88.7% | Epoch 5 (sgd) |
| RepViT-M0.9 | 0.646 | 86.3% | Epoch 1 (adamw) |
| ViT-Small/16 | 0.663 | 88.6% | Epoch 4 (sgd) |
| FastViT-T8 | 0.598 | 84.1% | 2-epoch smoke |
| StarNet-S1 | 0.590 | 86.9% | Epoch 15 (sgd) |
| SwiftFormer-XS | 0.492 | 80.8% | 2-epoch smoke (only one tested) |
| MobileNetV4-Small | 0.500 | 80.5% | 2-epoch smoke |

EfficientViT-B0 leads by a clear margin, though its own trajectory turned
out noisier than first thought (peak at epoch 11, not a clean climb —
epoch 29 fell back to 0.645, see its section above). Every other candidate's best result so
far is still from very early training (epoch 1 or the original 2-epoch
smoke test) — none of RepViT/MobileNetV4/FastViT have yet produced a later
checkpoint that beats their own early result.

## ONNX export & quantization (best 4 candidates)

Same scripts/conventions as the ViT-base's own (`Wheat-Agent-Backend/export_onnx.py` /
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

## Findings

- **The paper's own baseline hasn't been approached yet.** Best result
  (EfficientViT, F1=0.704) is 85% of the paper's ViT-base F1 (0.830) — real
  progress, but a meaningful gap remains, and unlike EfficientViT the other
  four candidates are well behind that.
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
