"""
Materializes (image, mask) patch pairs to disk for PDSNets training --
simpler than YOLO's prepare_yolo_data.py since PDSNets is a plain per-pixel
segmenter and just wants the binary mask directly, no polygon conversion.

Reuses the exact same verified patch logic (data/nwrd_patch_dataset.py) and
verified augmentation recipe (data/augmentation.py) as the YOLO26-seg
pipeline -- only this file's I/O layer differs.

Usage:
    python prepare_data.py --out ./pds_data --splits train val --augment
"""

import argparse
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "data"))
from nwrd_patch_dataset import NWRDPatchSegDataset, PATCH_SIZE  # noqa: E402
from augmentation import augment_pair, recheck_rust  # noqa: E402


def process_split(split: str, out_root: Path) -> dict:
    ds = NWRDPatchSegDataset(split=split, rust_only=True)
    images_out = out_root / "images" / split
    masks_out = out_root / "masks" / split
    images_out.mkdir(parents=True, exist_ok=True)
    masks_out.mkdir(parents=True, exist_ok=True)

    for i in range(len(ds)):
        image, mask = ds[i]
        stem = f"{split}_{i:05d}"
        image.save(images_out / f"{stem}.jpg", quality=95)
        Image.fromarray((mask * 255).astype(np.uint8)).save(masks_out / f"{stem}.png")

    return {"patches": len(ds)}


def process_split_augmented(split: str, out_root: Path) -> dict:
    ds = NWRDPatchSegDataset(split=split, rust_only=True)
    images_out = out_root / "images" / split
    masks_out = out_root / "masks" / split
    images_out.mkdir(parents=True, exist_ok=True)
    masks_out.mkdir(parents=True, exist_ok=True)

    stats = {"patches": 0, "dropped_after_augment": 0}

    for i, (img_path, mask_path, (x, y)) in enumerate(ds.samples):
        with Image.open(img_path) as im:
            raw_image = im.convert("RGB").crop((x, y, x + PATCH_SIZE, y + PATCH_SIZE))
        with Image.open(mask_path) as mk:
            raw_mask = mk.crop((x, y, x + PATCH_SIZE, y + PATCH_SIZE)).convert("L")

        candidates = {"orig": (raw_image, raw_mask)}
        candidates.update(augment_pair(raw_image, raw_mask))

        for name, (aug_image, aug_raw_mask) in candidates.items():
            still_rust, binary_mask = recheck_rust(aug_raw_mask)
            if not still_rust:
                stats["dropped_after_augment"] += 1
                continue

            stem = f"{split}_{i:05d}_{name}"
            aug_image.convert("RGB").save(images_out / f"{stem}.jpg", quality=95)
            Image.fromarray((binary_mask * 255).astype(np.uint8)).save(masks_out / f"{stem}.png")
            stats["patches"] += 1

    return stats


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="./pds_data", type=str)
    parser.add_argument("--splits", nargs="+", default=["train", "val"], choices=["train", "val", "test"])
    parser.add_argument("--augment", action="store_true", help="Train split only, matches hpc_training/preprocess.py.")
    args = parser.parse_args()

    out_root = Path(args.out)
    out_root.mkdir(parents=True, exist_ok=True)

    for split in args.splits:
        use_augment = args.augment and split == "train"
        print(f"Processing split '{split}' (augment={use_augment})...", flush=True)
        stats = (process_split_augmented if use_augment else process_split)(split, out_root)
        print(f"  -> {stats}", flush=True)


if __name__ == "__main__":
    main()
