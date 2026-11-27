"""Dataset over data/manifest.csv, and the preprocessing shared by training, eval and export.

The app must reproduce `eval_transform` exactly: apply EXIF rotation, resize the whole photo to 224x224
(bilinear, no crop), scale to [0,1], normalise with the model's mean/std, NCHW float32.
export.py writes these numbers to triage_preprocess.json.
"""

from __future__ import annotations

import csv
from pathlib import Path

import torch
from PIL import Image, ImageOps
from torch.utils.data import Dataset
from torchvision import transforms as T

from .config import ROOT

SIZE = 224


def read_manifest(path: Path = ROOT / "data" / "manifest.csv") -> list[dict]:
    with open(path, encoding="utf-8") as f:
        return list(csv.DictReader(f))


def train_transform(mean, std):
    return T.Compose([
        T.RandomResizedCrop(SIZE, scale=(0.5, 1.0), ratio=(0.75, 1.33)),
        T.RandomHorizontalFlip(),
        T.RandomVerticalFlip(),
        T.RandomRotation(20),
        # Small hue jitter only: yellow vs brown rust is a colour difference.
        T.ColorJitter(brightness=0.3, contrast=0.3, saturation=0.2, hue=0.02),
        T.ToTensor(),
        T.Normalize(mean, std),
    ])


def eval_transform(mean, std):
    return T.Compose([
        T.Resize((SIZE, SIZE), interpolation=T.InterpolationMode.BILINEAR),
        T.ToTensor(),
        T.Normalize(mean, std),
    ])


class ManifestDataset(Dataset):
    def __init__(self, rows: list[dict], class_ids: list[str], transform):
        self.rows = rows
        self.index = {c: i for i, c in enumerate(class_ids)}
        self.transform = transform

    def __len__(self):
        return len(self.rows)

    def __getitem__(self, i):
        r = self.rows[i]
        with Image.open(ROOT / r["path"]) as im:
            x = self.transform(ImageOps.exif_transpose(im).convert("RGB"))
        return x, self.index[r["class_id"]]

    def targets(self) -> list[int]:
        return [self.index[r["class_id"]] for r in self.rows]


def load_checkpoint(path: Path, device="cpu"):
    import timm
    ck = torch.load(path, map_location=device, weights_only=False)
    model = timm.create_model(ck["model_name"], pretrained=False, num_classes=len(ck["class_ids"]))
    model.load_state_dict(ck["state_dict"])
    model.eval()
    return model, ck
