# Lightweight Models — Novelty Workstreams

This folder holds all the "make it smaller" research that sits on top of the reproduced
RDM pipeline in `../Wheat-Agent-Backend`. It is deliberately kept separate from that repo
(which stays scoped to "the paper's pipeline + its verified eval scripts") so this novelty
work doesn't get mixed into what is otherwise a fork of the paper's own GitHub repo.

**Note on version control**: `Wheat-Agent-Backend` is its own git repo (remote:
`DLL-NWRD/Co-salient-feature-extraction-for-WRD`). This folder is not inside that repo and
`Research/` itself isn't a git repo either, so nothing here is currently version-controlled.
Worth deciding separately whether this folder gets its own `git init` at some point.

## Scope (see `../Model_Research.md` and `../Status.md` for the full research context)

1. **Segmentation candidates** (`segmentation/`) — replace DCFM (97.34 GFLOPs) with something
   much lighter, priority order revised for implementation feasibility:
   - `pdsnets/` — LinkNet + ResNet-18 backbone (via `segmentation_models_pytorch`), reduced
     channel-width variants. Starting point: real params (6.50M / 2.90M), benchmarked on wheat
     stripe rust specifically in its own paper, standard architecture = fastest to get running.
   - `pidnet_lw/` — adapt the official PIDNet repo with PIDNet-LW's described compression
     (P-branch conv stack cut by 1/3, redesigned Basic/BottleNeck blocks).
   - `yolo26seg/` — Ultralytics YOLO26-seg nano, pretrained on COCO-Seg, easiest to get a first
     number from, but instance-segmentation is a paradigm mismatch vs. DCFM's direct mask output.
   - `mixseg/` — stretch goal only. No public implementation exists; would require a full
     reimplementation from the paper's architecture description (Mix Transformer + Position
     Indexer + Local Optimization Module). Best task-fit on paper, highest effort.
2. **Classification candidates** (`classification/`) — not started yet. Candidates already
   identified: MobileNetV4, RepViT, FastViT, EfficientViT. Lower priority than segmentation
   since the retrained ViT-base already fits acceptably and there's no urgent case to replace it.
3. **LLM/VLM distillation** (`llm_distillation/`) — not started yet. This is the actual
   architectural novelty for the thesis (per direct guidance): distill/fine-tune a small
   model (leading candidate: LFM2.5-VL-450M) on synthetic (question, retrieved-context, answer)
   triples generated from the verified RAG corpus (`../Wheat-Agent/Dataset/rag_staging`), using
   the existing Gemma 4 E2B as teacher/data-generator. Evaluated via RAGAS against the teacher.
   Open decision: text-only LLM distillation vs. true image-grounded VLM distillation — changes
   the training-data design.

## Data

Reuses the same dataset already verified elsewhere in this project — does **not** duplicate it:
- `../NWRD/{train (raw, via NWRD_original_from123server/train+val_90images), val, test}` — the
  real, paper-matching split.
- Patch generation protocol must match what's already verified in
  `../Wheat-Agent-Backend/eval_true_protocol.py` (non-overlapping 224x224 grid, discard boundary
  patches, GT threshold >150, rust-patch threshold >150 strict) — `data/` in this folder should
  import/reuse that logic rather than re-deriving it, to avoid a repeat of the whole
  patch-protocol mismatch saga documented in `../Status.md`.

## Training environment

Local machine is CPU-only (torch 2.7.1+cpu confirmed). Same pattern as the ViT retrain: write
and smoke-test training scripts locally on a handful of images/steps, then run the real training
on Colab GPU.

## Evaluation

Every candidate must be scored with the *same* protocol as DCFM's own Table 4 reproduction
(`../Wheat-Agent-Backend/eval_table4_rdm.py`) so F1/IoU/GFLOPs numbers are directly comparable —
no candidate gets its own bespoke eval script.

## Status

Nothing implemented yet. This is the folder skeleton only, set up to decide structure before
writing any training code.
