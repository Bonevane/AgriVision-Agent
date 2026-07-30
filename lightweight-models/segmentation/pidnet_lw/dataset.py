"""PyTorch Dataset reading the (image, mask) pairs materialized by
../pdsnets/prepare_data.py -- reused directly, no need to regenerate the
same plain image+mask patches for a second single-image segmenter."""

from pathlib import Path

import numpy as np
import torch
from PIL import Image
from torch.utils.data import Dataset
from torchvision import transforms

IMAGENET_MEAN = [0.485, 0.456, 0.406]
IMAGENET_STD = [0.229, 0.224, 0.225]


class PIDNetPatchDataset(Dataset):
    def __init__(self, data_root: str, split: str):
        images_dir = Path(data_root) / "images" / split
        masks_dir = Path(data_root) / "masks" / split
        self.pairs = sorted(
            (p, masks_dir / p.name.replace(".jpg", ".png")) for p in images_dir.glob("*.jpg")
        )
        for img_p, mask_p in self.pairs:
            if not mask_p.exists():
                raise FileNotFoundError(f"Missing mask for {img_p.name}: expected {mask_p}")

        self.image_transform = transforms.Compose(
            [transforms.ToTensor(), transforms.Normalize(mean=IMAGENET_MEAN, std=IMAGENET_STD)]
        )

    def __len__(self):
        return len(self.pairs)

    def __getitem__(self, idx):
        img_path, mask_path = self.pairs[idx]
        image = Image.open(img_path).convert("RGB")
        mask = Image.open(mask_path).convert("L")

        image_t = self.image_transform(image)
        mask_t = torch.from_numpy((np.array(mask) > 127).astype(np.float32)).unsqueeze(0)  # (1, H, W)

        return image_t, mask_t
