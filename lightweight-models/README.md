# Lightweight Models — Novelty Workstreams

This folder holds all the "make it smaller" research that sits on top of the reproduced
RDM pipeline in `../segmentation-baseline`. It is deliberately kept separate from that repo
(which stays scoped to "the paper's pipeline + its verified eval scripts") so this novelty
work doesn't get mixed into what is otherwise a fork of the paper's own GitHub repo.

**Version control**: this folder is its own git repo (`git init` done, initial commits made).
`segmentation-baseline` is a separate git repo (remote: `DLL-NWRD/Co-salient-feature-extraction-for-WRD`).
`Research/` itself is still not a repo. Generated training data (`*_data/`, `*_data_augmented/`),
training runs/checkpoints, and downloaded pretrained weights are gitignored — only source code
and small verification artifacts (comparison images) are tracked.

## The actual priority, established after the vision-model work started

The architectural novelty for the thesis is **distilling the LLM/VLM** (see
`llm_distillation/` below) — the segmentation/classification candidate work here is groundwork
("confirm the vision stage already fits mobile constraints") rather than a co-equal novelty
claim. Still worth doing properly since it's the prerequisite, but don't lose sight of which
part is the actual contribution.

## Segmentation candidates (`segmentation/`) — replace DCFM (97.34 GFLOPs)

**Key architectural fact that shapes everything below**: DCFM is a *multi-image co-saliency*
model — it needs a GROUP of patches (up to 12) together to compute its cross-patch contrastive
loss, which is why the existing pipeline has a `group_rust_patches`/`run_dcfm_on_groups` step.
None of the four candidates below have that mechanism — they're all single-image segmenters
(YOLO26-seg is single-image *instance* segmentation, the other three are single-image *semantic*
segmentation). Practical consequence: no candidate's eval/inference needs grouping at all — just
classify, then run the segmenter on one patch at a time.

**Mask-connectivity finding** (`data/analyze_mask_connectivity.py`, run against the 684 verified
test rust patches): 61.8% of rust patches have one connected blob, 38.2% have 2+ separate blobs
(mean 1.6, only 1.2% of blobs are noise under 10px). This means YOLO26-seg's per-instance format
is a legitimate fit for real chunk of this data, not a forced mismatch — instances are derived
automatically via connected-component labeling on the existing binary masks, no new annotation
needed.

### `yolo26seg/` — status: **built, smoke-tested, real training running on Colab**

- `prepare_yolo_data.py` — converts binary rust masks to YOLO instance-segmentation polygon
  labels (connected components -> contours -> simplified polygons, blobs <10px dropped as
  noise). `--augment` flag applies the paper's
  6-transform augmentation (ported verbatim in `../../data/augmentation.py`) to the train split
  only. **Verified: produces exactly 13,437 augmented rust patches, an exact match to the
  paper's Table 1 count.**
- `train.py` — thin wrapper around Ultralytics' `YOLO(...).train(...)`. Smoke-test defaults
  (2 epochs, batch 8, cpu); real-run flags documented in the file's docstring.
- `colab_train.ipynb` — the real training run (100 epochs, matching DCFM's own epoch count for
  comparability, GPU). Mirrors `hpc_training/colab_train.ipynb`'s pattern: mount Drive, unzip to
  local runtime disk, sanity-check patch counts before spending GPU time, periodic Drive
  checkpoint copies for disconnect resilience, resume instructions.
- `yolo_data.zip`/`yolo_data_augmented.zip` — gitignored, regenerate via `prepare_yolo_data.py`.
- **Smoke test result** (2 epochs, unaugmented, local CPU): precision=0.76, recall=0.16,
  F1=0.26, IoU=0.15 on the real test-set eval harness. Not good (expected — 2 epochs), but
  clearly non-random (precision well above chance) — confirms both the architecture can learn
  this task and the eval harness itself is correct, before committing to the real Colab run.
- **Label fidelity check**: reconstructed the polygon labels back into masks and compared
  pixel-for-pixel against the true ground truth on 5 sample patches — 82-96% overlap (mostly
  93-96%). The gap is from polygon-simplification rounding off sharp corners (`APPROX_EPSILON_FRAC`
  in `prepare_yolo_data.py`), not misalignment or corruption. Only affects training (what shape
  YOLO learns to output) — evaluation always re-derives ground truth fresh from the original
  NWRD mask files, never from the generated labels, so this doesn't bias the score comparison
  against DCFM.

### `pdsnets/` — status: **code written, data prep running, not yet smoke-tested**

LinkNet + ResNet-18 backbone via `segmentation_models_pytorch` (`smp.Linknet(encoder_name=
"resnet18", ...)` gives 11.66M params — close to PDSNets' own documented x1.0 variant's 11.53M).
Notably, PDSNets' own paper benchmarked on wheat stripe rust specifically as one of its three
validation diseases.
- `prepare_data.py` — same augmentation/patch logic as YOLO's, but materializes plain
  `(image.jpg, mask.png)` pairs, no polygon conversion needed (PDSNets is a per-pixel segmenter).
- `dataset.py` — PyTorch `Dataset` reading those pairs, ImageNet-normalized.
- `train.py` — standard BCE+Dice loss (not DCFM's IoU+self-contrastive loss — no cross-patch
  mechanism to support that loss term). Smoke-test defaults match YOLO's pattern.
- `../../eval/eval_pdsnets.py` — same verified-protocol eval harness pattern as YOLO's.

### `pidnet_lw/` — status: **not started**

Plan: adapt the official PIDNet GitHub repo with PIDNet-LW's described compression (P-branch
conv stack cut by 1/3, redesigned Basic/BottleNeck blocks) — no dedicated PIDNet-LW repo exists,
so this needs hand-implementation on top of the official PIDNet codebase.

### `mixseg/` — status: **stretch goal only, not started**

No public implementation exists anywhere. Best task-fit on paper (purpose-built for leaf disease
lesion segmentation) but would need a full reimplementation from the architecture description
(Mix Transformer + Position Indexer + Local Optimization Module) — highest effort, lowest
confidence of the four. Only pursue if PDSNets/PIDNet-LW/YOLO26-seg don't hit the target
accuracy/GFLOPs tradeoff.

## Classification candidates (`classification/`) — not started

MobileNetV4, RepViT, FastViT, EfficientViT identified as candidates. Lower priority — the
retrained ViT-base (`../segmentation-baseline/crossvit/best_final.pth`) already tracks the paper's
numbers closely, so there's no urgent case to replace it yet.

## LLM/VLM distillation (`llm_distillation/`) — not started, but is the actual thesis novelty

Distill/fine-tune a small model (leading candidate: LFM2.5-VL-450M) on synthetic
(question, retrieved-context, answer) triples generated from the verified RAG corpus
(`../rag-agent/Dataset/rag_staging`), using Gemma 4 E2B as teacher/data-generator. Evaluated
via RAGAS against the teacher. **Open decision, blocks the data-generation design**: text-only
LLM distillation (matches the current chat tab) vs. true image-grounded VLM distillation
(model reasons directly over the leaf photo, not just a rust/no-rust label).

## Data

Reuses the same dataset already verified elsewhere in this project — does **not** duplicate it.
`data/nwrd_patch_dataset.py` provides `NWRDPatchSegDataset(split, rust_only)`:
- `train`/`val` read from `../data/nwrd-hpc/{train,val}` (the already-correctly-split 85/5
  raw images). **Not** from `NWRD/NWRD_original_from123server/train+val_90images` — that folder
  is the *unsplit* 90-image pool and contains all 5 val images too (confirmed by direct overlap
  check) — using it for `train` would leak validation images into training. This was an actual
  bug caught and fixed during this work, not a hypothetical.
- `test` reads from `../data/nwrd/test` — the verified split.
- Patch generation is a verbatim port of `eval_true_protocol.py`/`eval_table4_rdm.py`'s own
  `create_patches_original` (non-overlapping 224x224 grid, discard boundary patches, GT
  threshold >150, rust-patch threshold >150 strict) — the only parts of `server_onnx.py` proven
  correct are the exact call chain those two scripts exercise (`load_models`,
  `classify_patches_with_vit`, `group_rust_patches`, `run_dcfm_on_groups`); nothing else in that
  file (including its own separate, differently-behaved `create_patches()`) should be assumed
  correct just by being in the same file.

`data/augmentation.py` ports the paper's 6-transform augmentation verbatim from
`hpc_training/preprocess.py` (horizontal/vertical flip, horizontal/vertical shear, gamma-darken
applied to the flipped copy specifically, 45-degree rotation) — applied identically to image and
mask, including gamma-darkening the mask itself (looks odd, is intentional — the whole point of
the post-augmentation rust-recheck is to catch cases where that shifts pixels below threshold).

## Training environment

Local machine is CPU-only (torch 2.7.1+cpu confirmed). Pattern for every candidate: write and
smoke-test training scripts locally on the small/unaugmented dataset first, verify the eval
harness against that smoke-trained checkpoint (confirms both "does it learn anything" and "is
the scoring code itself correct" before trusting either), *then* move the real training run to
Colab GPU on the full augmented dataset.

## Evaluation

Every candidate is scored with the same protocol as `eval_table4_rdm.py`'s verified Table 4
reproduction: same patch grid, same GT threshold, same classify-first step (reusing
`server_onnx.py`'s verified `load_models`/`classify_patches_with_vit`), same pixel-level
TP/FP/FN/TN pooled over the whole test set. The only thing that changes per candidate is what
replaces DCFM's `group_rust_patches`/`run_dcfm_on_groups` step — a plain one-patch-at-a-time
call to that candidate's own model.

**Known gotcha, already hit once**: default to `../segmentation-baseline/crossvit/best_final.pth`
for `--vit-path`, not `nwrdf_15.pth`. The latter is the original shipped checkpoint — already
established elsewhere in this project as not reproducing the paper's numbers, and it also fails
to unpickle under the current `transformers` 5.14.0 (pickled against older/incompatible internal
class names). `best_final.pth` is the verified, paper-matching retrained checkpoint.

## Status summary

| Track | Status |
|---|---|
| YOLO26-seg | Data prep + augmentation done (13,437 patches, exact paper match), smoke-tested locally, eval harness verified (both numerically and via label-fidelity visual check), real training running on Colab now |
| PDSNets | Code written (data prep, dataset, train, eval), data prep running, not yet smoke-tested |
| PIDNet-LW | Not started |
| MixSeg | Not started (stretch goal) |
| Classification candidates | Not started |
| LLM/VLM distillation | Not started — blocked on the text-vs-VLM scope decision |
