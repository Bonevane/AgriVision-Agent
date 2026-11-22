# AgriVision Agent

Offline wheat-rust advisor: segments rust from a phone photo, measures severity, and answers with
advice from a verified Pakistani knowledge base.

**Team docs:** [work plan](docs/WORK_PLAN.md) (who does what, datasets) and [research lines](docs/RESEARCH_LINES.md).

This repo combines four previously separate repos. Their full commit histories are kept, moved
into the folders below.

| Folder | What it is | Previously |
|---|---|---|
| `segmentation-baseline/` | Published ViT-base + DCFM baseline (Anwar et al. 2025), ONNX server, evaluation scripts | `Wheat-Agent-Backend` (fork of DLL-NWRD/Co-salient-feature-extraction-for-WRD) |
| `lightweight-models/` | Lightweight classifiers and segmenters, training, ONNX export, evaluation | `Lightweight-Models` |
| `rag-agent/` | Legacy desktop RAG agent; its knowledge base (`Dataset/rag_v4`) and evaluation set | `Wheat-Agent` (fork of Saim-Kaleem/Wheat-Agent) |
| `mobile-app/` | Flutter Android app (on-device vision + RAG), research and farmer builds | `wheat_agent_mobile` |
| `triage-model/` | Crop + disease triage classifier that routes photos to the rust pipeline (see its README) | new |
| `data/nwrd/` | NWRD dataset, original split (used by the Table 3/4 evals) | `NWRD` |
| `data/nwrd-hpc/` | NWRD train/val (85/5) read by `lightweight-models/data/nwrd_patch_dataset.py` | `NWRD_raw_for_hpc` |

Datasets are stored with Git LFS: run `git lfs install` once before cloning.

Not tracked (kept locally only): `data/nwrdf/` (an unused re-split), model weights (`*.pth`,
`*.pt`, `segmentation-baseline/onnx_models/`), `FYP/`, `Literature/`, `SAgrIoT/`.

## Setup

**Vision (`lightweight-models/` and `segmentation-baseline/`)** share one environment, Python 3.9:

```bash
cd lightweight-models
python3 -m venv .venv
./.venv/bin/pip install -r eval/requirements-mac.txt
```

`segmentation-baseline/requirements.txt` is the original upstream file (torch 1.7) and is not
used. Run the baseline with the vision environment, using the ONNX ViT (the PyTorch
`best_final.pth` can't be unpickled, see `lightweight-models/HUE_DEPENDENCE_RESULTS.md`):

```bash
cd segmentation-baseline
../lightweight-models/.venv/bin/python eval_table4_rdm.py --use-onnx --vit-path onnx_models/vit_model_retrained.onnx
```

**RAG agent (`rag-agent/`)**, Python 3.12:

```bash
cd rag-agent
python3.12 -m venv .venv
./.venv/bin/pip install -r requirements.txt
```

**Mobile app (`mobile-app/`)**: `flutter pub get`, then `flutter run` (research build) or
`flutter run --flavor farmer -t lib/main_farmer.dart` (farmer build). See `mobile-app/README.md`.

The mobile app's farmer build is the product; `rag-agent/` is kept for its knowledge base. Planned
work is in `ROADMAP.md`.
