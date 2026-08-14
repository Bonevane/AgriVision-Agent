import json


def md(src):
    return {"cell_type": "markdown", "metadata": {}, "source": src.splitlines(keepends=True)}


def code(src):
    return {"cell_type": "code", "execution_count": None, "metadata": {}, "outputs": [], "source": src.splitlines(keepends=True)}


cells = [
md("""# Lightweight ViT-classifier candidates -- training (Colab)

Before running: `Runtime` menu -> `Change runtime type` -> select a GPU (T4 is fine on the free tier).

One shared notebook for all 5 candidates (MobileNetV4, RepViT, StarNet, EfficientViT, FastViT) --
they're all plain `timm.create_model(..., num_classes=2)` backbones with an identical training
interface, unlike the 4 segmentation candidates which were genuinely different architectures.
Set `TIMM_MODEL` in the training cell to switch which one this run trains.

Same rust/non-rust patch classification task as the retrained ViT-base (Table 3) -- same data,
same verified preprocess.py, same train/val split (85/5 images)."""),

md("""## 1. Mount Google Drive
Upload `classification_shared_data.zip` (the `shared_data/` folder, zipped) to your Drive root."""),

code("""from google.colab import drive
drive.mount('/content/drive')"""),

code("""import torch
print('CUDA available:', torch.cuda.is_available())
print('Device:', torch.cuda.get_device_name(0) if torch.cuda.is_available() else 'CPU (go to Runtime > Change runtime type and pick a GPU)')"""),

md("""## 2. Unzip the bundle onto the fast local runtime disk"""),

code("""DRIVE_ZIP_PATH = '/content/drive/MyDrive/classification_shared_data.zip'

import zipfile, os
os.makedirs('/content/wheat_cls', exist_ok=True)
with zipfile.ZipFile(DRIVE_ZIP_PATH, 'r') as zf:
    zf.extractall('/content/wheat_cls')
print('Extracted:')
!find /content/wheat_cls -maxdepth 3"""),

md("""## 3. Install dependencies
Colab already ships PyTorch + CUDA. `timm` is the only thing missing."""),

code("""!pip install -q timm"""),

md("""## 4. Sanity check before spending GPU time
Train should be rebalanced (equal rust/non_rust counts, ~13k each matching the paper's Table 1
augmented-NWRD figure); val stays unbalanced/unaugmented (95 rust, ~1831 non_rust)."""),

code("""train_root = '/content/wheat_cls/train/calssification'
val_root = '/content/wheat_cls/val/calssification'
for split, root in [('train', train_root), ('val', val_root)]:
    n_rust = len(os.listdir(os.path.join(root, 'rust')))
    n_non_rust = len(os.listdir(os.path.join(root, 'non_rust')))
    print(f'{split}: rust={n_rust} non_rust={n_non_rust}')"""),

md("""## 5. Get the code onto Colab
Upload `dataset.py` and `train.py` (from `Lightweight-Models/classification/`) into a folder here,
e.g. `/content/cls_code/`."""),

code("""import sys
sys.path.insert(0, '/content/cls_code')
from dataset import RustPatchClassificationDataset  # sanity import check -- should not error"""),

md("""## 6. Train

**Set `TIMM_MODEL` to the candidate this run trains:**
- `mobilenetv4_conv_small.e2400_r224_in1k` (2.50M params)
- `repvit_m0_9.dist_300e_in1k` (4.72M params)
- `starnet_s1.in1k` (2.68M params)
- `efficientvit_b0.r224_in1k` (2.13M params) -- current best, F1=0.704 (epoch 11, sgd)
- `fastvit_t8.apple_in1k` (3.26M params)
- `swiftformer_xs.dist_in1k` (3.03M params) -- weakest smoke test so far (F1=0.492), low priority
- `vit_tiny_patch16_224.augreg_in21k_ft_in1k` (5.52M params) -- **same architecture as the paper's
  ViT-base** (standard multi-head self-attention, not a CNN-hybrid), just much smaller (86M->5.5M).
  Strongest smoke test of any candidate so far (F1=0.656) -- prioritize this for a full run.
- `vit_small_patch16_224.augreg_in21k_ft_in1k` (21.67M params) -- same family as ViT-Tiny, 4x
  larger. Smoke test (F1=0.645) landed almost identical to ViT-Tiny's despite the size difference,
  so ViT-Tiny is the better size/accuracy tradeoff to try first.

**Set `RECIPE` to `'sgd'` or `'adamw'`** -- `train.py` now supports both, each with its own
defaults (no need to pass `--epochs`/`--batch`/`--lr`/`--weight-decay` by hand):

- `sgd` (fixed LR, no scheduler, no early stopping, 50 epochs, lr=3e-5) -- matches
  `hpc_training/train_vit.py`'s methodology, the recipe verified to work on this exact task.
  `lr=3e-5` rather than train_vit.py's coded `3e-8`: Status.md's account of the ViT-base run found
  train_loss barely moved for ~25 epochs even at that value, so 3e-5 is the starting point here
  instead of rediscovering the same stall. **Watch the first few epochs' `train_loss`** -- if it's
  still flat, stop and restart with a further bump (e.g. `--lr 3e-4`) rather than waiting out all 50.
- `adamw` (AdamW + weight decay + ReduceLROnPlateau + early stopping, 100 epochs) -- the
  segmentation candidates' recipe. Worth trying per-candidate rather than assuming one recipe wins
  across the board: RepViT's full 50-epoch `sgd` run scored **F1=0.582**, actually *below* its own
  2-epoch `adamw` smoke test (F1=0.601) -- for that architecture at least, `sgd` alone isn't the
  answer. EfficientViT's `sgd` run, by contrast, has been climbing steadily (0.667 @ ep4 -> 0.691 @
  ep26). Try both per candidate and compare.

`--drive-checkpoint-dir` copies `last.pth`/`best.pth`/`last_epoch.txt` to Drive every epoch. The
checkpoint folder name includes the recipe, so `sgd` and `adamw` runs of the same model land in
separate Drive folders instead of overwriting each other."""),

code("""TIMM_MODEL = 'vit_tiny_patch16_224.augreg_in21k_ft_in1k'  # <-- change this per run
RECIPE = 'sgd'  # <-- 'sgd' or 'adamw'

import re
model_slug = re.sub(r'[^a-zA-Z0-9_]', '_', TIMM_MODEL)
DRIVE_CKPT_DIR = f'/content/drive/MyDrive/classifier_checkpoints/{model_slug}_{RECIPE}'

!python /content/cls_code/train.py \\
  --timm-model {TIMM_MODEL} \\
  --train-dir /content/wheat_cls/train/calssification \\
  --val-dir /content/wheat_cls/val/calssification \\
  --recipe {RECIPE} \\
  --device cuda \\
  --out /content/checkpoints \\
  --drive-checkpoint-dir {DRIVE_CKPT_DIR}"""),

md("""## If the session disconnects mid-run

1. Reconnect, re-run cells 1-5 (mount, unzip, install, sanity check, get the code back onto Colab).
2. Check `{DRIVE_CKPT_DIR}/last_epoch.txt` for the last completed epoch number.
3. Re-run training with the SAME `--recipe`, plus `--resume-from` and `--start-epoch` (weights-only
   resume -- optimizer/scheduler state is never saved, so an `adamw` resume restarts its
   ReduceLROnPlateau/early-stopping state from scratch rather than from where it left off):

```
!python /content/cls_code/train.py \\
  --timm-model efficientvit_b0.r224_in1k \\
  --train-dir /content/wheat_cls/train/calssification \\
  --val-dir /content/wheat_cls/val/calssification \\
  --recipe sgd --device cuda \\
  --out /content/checkpoints \\
  --drive-checkpoint-dir /content/drive/MyDrive/classifier_checkpoints/efficientvit_b0_r224_in1k_sgd \\
  --resume-from /content/drive/MyDrive/classifier_checkpoints/efficientvit_b0_r224_in1k_sgd/last.pth \\
  --start-epoch 23
```"""),

md("""## 7. When done: download the checkpoint"""),

code("""from google.colab import files
files.download(f'{DRIVE_CKPT_DIR}/best.pth')"""),

md("""## 8. Bring it back for evaluation

```
python eval/eval_classifier.py --timm-model efficientvit_b0.r224_in1k --weights /path/to/best.pth
```

Same protocol as the paper's Table 3 and this project's own retrained-ViT reproduction --
directly comparable."""),

md("""## 9. Repeat for the other candidates (and the other recipe)
Change `TIMM_MODEL` and/or `RECIPE` in the training cell and re-run cells 6-8. Data/code cells (1-5)
don't need to be re-run in the same session. Since which recipe wins isn't the same answer for every
architecture (see cell 6), it's worth running both recipes for a candidate before deciding it
underperforms -- RepViT's `adamw` run hasn't been tried yet as of this writing."""),
]

nb = {
    "cells": cells,
    "metadata": {
        "kernelspec": {"display_name": "Python 3", "language": "python", "name": "python3"},
        "language_info": {"name": "python"},
        "accelerator": "GPU",
    },
    "nbformat": 4,
    "nbformat_minor": 5,
}

out = r"C:\Users\HP\Desktop\Projects\Research\Lightweight-Models\classification\colab_train_classifiers.ipynb"
with open(out, "w", encoding="utf-8") as f:
    json.dump(nb, f, indent=1)
print("saved:", out)
