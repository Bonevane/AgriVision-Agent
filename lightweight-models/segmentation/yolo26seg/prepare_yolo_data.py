"""
Converts NWRD's binary rust/no-rust patch masks into Ultralytics YOLO
instance-segmentation label format (one normalized polygon per line per
connected rust blob), and materializes the patch images to disk -- both are
required by Ultralytics' training API, which expects a plain images/+labels/
folder structure, not on-the-fly patches.

Only rust patches are used (rust_only=True) -- consistent with how DCFM
itself is only ever run on ViT-flagged-rust patches in the existing pipeline
(see server_onnx.py's group_rust_patches / run_dcfm_on_groups call chain).
Non-rust patches never reach the segmenter, so there's no reason to train
the segmenter on them either.

Blobs smaller than MIN_BLOB_AREA are dropped as noise, matching the
threshold used in data/analyze_mask_connectivity.py's connectivity analysis
(where only 1.2% of blobs fell below this size).

Usage:
    python prepare_yolo_data.py --out ./yolo_data
"""

import argparse
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "data"))
from nwrd_patch_dataset import NWRDPatchSegDataset, PATCH_SIZE  # noqa: E402
from augmentation import augment_pair, recheck_rust  # noqa: E402

MIN_BLOB_AREA = 10  # pixels; matches analyze_mask_connectivity.py's noise threshold
APPROX_EPSILON_FRAC = 0.01  # fraction of contour perimeter, for polygon simplification
CLASS_ID = 0  # single class: "rust"


def mask_to_yolo_polygons(mask_u8: np.ndarray) -> list[list[float]]:
    """Returns a list of polygons (each a flat [x1,y1,x2,y2,...] list, normalized
    to 0-1 by patch size), one per connected rust blob above MIN_BLOB_AREA."""
    contours, _hierarchy = cv2.findContours(mask_u8, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)

    polygons = []
    for contour in contours:
        area = cv2.contourArea(contour)
        if area < MIN_BLOB_AREA:
            continue
        perimeter = cv2.arcLength(contour, True)
        epsilon = APPROX_EPSILON_FRAC * perimeter
        simplified = cv2.approxPolyDP(contour, epsilon, True)
        if len(simplified) < 3:
            # Degenerate polygon (line/point) after simplification -- fall back
            # to the unsimplified contour rather than dropping a real blob.
            simplified = contour
            if len(simplified) < 3:
                continue

        points = simplified.reshape(-1, 2).astype(np.float64)
        points[:, 0] /= PATCH_SIZE  # x
        points[:, 1] /= PATCH_SIZE  # y
        points = np.clip(points, 0.0, 1.0)
        polygons.append(points.flatten().tolist())

    return polygons


def write_label_file(path: Path, polygons: list[list[float]]):
    lines = []
    for poly in polygons:
        coord_str = " ".join(f"{v:.6f}" for v in poly)
        lines.append(f"{CLASS_ID} {coord_str}")
    path.write_text("\n".join(lines), encoding="utf-8")  # empty file if no polygons -- valid YOLO format


def process_split(split: str, out_root: Path) -> dict:
    ds = NWRDPatchSegDataset(split=split, rust_only=True)
    images_out = out_root / "images" / split
    labels_out = out_root / "labels" / split
    images_out.mkdir(parents=True, exist_ok=True)
    labels_out.mkdir(parents=True, exist_ok=True)

    stats = {"patches": 0, "instances": 0, "empty_labels": 0}

    for i in range(len(ds)):
        image, mask = ds[i]
        mask_u8 = (mask > 0).astype(np.uint8)

        polygons = mask_to_yolo_polygons(mask_u8)
        if not polygons:
            stats["empty_labels"] += 1

        stem = f"{split}_{i:05d}"
        image.save(images_out / f"{stem}.jpg", quality=95)
        write_label_file(labels_out / f"{stem}.txt", polygons)

        stats["patches"] += 1
        stats["instances"] += len(polygons)

    return stats


def process_split_augmented(split: str, out_root: Path) -> dict:
    """Train-only: for each raw rust patch, reads it from disk ONCE, then
    generates the original + 6 augmented (image, mask) copies entirely in
    memory (no repeat reads of the large source images), re-checks each
    against the rust threshold (matching preprocess.py's
    resplit_after_augmentation), and writes polygons only for the copies
    that still qualify as rust after their transform."""
    ds = NWRDPatchSegDataset(split=split, rust_only=True)
    images_out = out_root / "images" / split
    labels_out = out_root / "labels" / split
    images_out.mkdir(parents=True, exist_ok=True)
    labels_out.mkdir(parents=True, exist_ok=True)

    stats = {"patches": 0, "instances": 0, "empty_labels": 0, "dropped_after_augment": 0}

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

            polygons = mask_to_yolo_polygons(binary_mask)
            if not polygons:
                stats["empty_labels"] += 1

            stem = f"{split}_{i:05d}_{name}"
            aug_image.convert("RGB").save(images_out / f"{stem}.jpg", quality=95)
            write_label_file(labels_out / f"{stem}.txt", polygons)

            stats["patches"] += 1
            stats["instances"] += len(polygons)

    return stats


def write_data_yaml(out_root: Path):
    content = (
        f"path: {out_root.resolve().as_posix()}\n"
        "train: images/train\n"
        "val: images/val\n"
        "names:\n"
        "  0: rust\n"
    )
    (out_root / "data.yaml").write_text(content, encoding="utf-8")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="./yolo_data", type=str)
    parser.add_argument("--splits", nargs="+", default=["train", "val"], choices=["train", "val", "test"])
    parser.add_argument(
        "--augment",
        action="store_true",
        help="Apply the paper's 6-transform augmentation to the 'train' split only (matches "
        "hpc_training/preprocess.py). Never applied to val/test.",
    )
    args = parser.parse_args()

    out_root = Path(args.out)
    out_root.mkdir(parents=True, exist_ok=True)

    for split in args.splits:
        use_augment = args.augment and split == "train"
        print(f"Processing split '{split}' (augment={use_augment})...", flush=True)
        stats = (process_split_augmented if use_augment else process_split)(split, out_root)
        extra = f", {stats['dropped_after_augment']} dropped post-augment (rust pixels lost)" if use_augment else ""
        print(
            f"  {stats['patches']} patches -> {stats['instances']} instances "
            f"({stats['empty_labels']} patches ended up with 0 instances after noise filtering{extra})",
            flush=True,
        )

    if "train" in args.splits and "val" in args.splits:
        write_data_yaml(out_root)
        print(f"\nWrote data.yaml -> {out_root / 'data.yaml'}")


if __name__ == "__main__":
    main()
