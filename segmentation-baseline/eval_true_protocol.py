"""
Replicates the ACTUAL preprocessing pipeline found in dataset_preprocessing.ipynb
(the original author's own script that built the classification/segmentation
test folders), not our earlier best-guess reconstruction.

Key corrections vs. our earlier attempts:
  - Patch grid: incomplete boundary patches are discarded entirely (matches
    dataset_preprocessing.ipynb's `while (y + patch_size < img.shape[0])`
    loop), not clamped/reused like server.py/server_onnx.py's create_patches.
  - Ground truth binarization threshold: > 150 (not > 127).
  - Rust/non-rust decision: count > 150 (strict), not >= 150.
  - No augmentation, no class rebalancing (both are training-only steps per
    the notebook's own markdown cells).

Run against NWRDF/test (images 91-100), the correct test split confirmed by
the CoSODmaps/pred/NWRD numbering.
"""

import argparse
import numpy as np
from PIL import Image
from pathlib import Path
import server_onnx as backend

REPO_ROOT = Path(__file__).parent
IMAGES_DIR = REPO_ROOT.parent / "data" / "nwrd" / "test" / "images"
MASKS_DIR = REPO_ROOT.parent / "data" / "nwrd" / "test" / "masks"

PATCH_SIZE = 224
GT_BINARIZE_THRESHOLD = 150
RUST_PIXEL_COUNT_THRESHOLD = 150


RESIZE_FILTERS = {
    "lanczos": Image.LANCZOS,
    "bicubic": Image.BICUBIC,
    "bilinear": Image.BILINEAR,
    "nearest": Image.NEAREST,
    "box": Image.BOX,
    "hamming": Image.HAMMING,
}


def resize_image_max_dim_with_filter(image: Image.Image, max_dim: int, resample) -> Image.Image:
    """Same scaling math as server_onnx.resize_image_max_dim, but with a
    swappable resample filter for testing (production always uses LANCZOS)."""
    width, height = image.size
    current_max = max(width, height)
    if current_max <= max_dim:
        return image
    scale = max_dim / current_max
    new_width, new_height = int(width * scale), int(height * scale)
    return image.resize((new_width, new_height), resample)


def create_patches_original(image: Image.Image):
    """Ports dataset_preprocessing.ipynb's create_patches() exactly: discards
    incomplete boundary patches instead of clamping/reusing the last patch."""
    width, height = image.size
    x = y = 0
    coords = []
    while y + PATCH_SIZE < height:
        if x + PATCH_SIZE > width:
            x = 0
            y += PATCH_SIZE
        if y + PATCH_SIZE <= height and x + PATCH_SIZE <= width:
            coords.append((x, y))
        x += PATCH_SIZE
    patches = [image.crop((px, py, px + PATCH_SIZE, py + PATCH_SIZE)) for px, py in coords]
    return patches, coords


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--vit-path", default="./crossvit/nwrdf_15.pth")
    parser.add_argument("--use-onnx", action="store_true", help="Treat --vit-path as an ONNX model and run via ONNX Runtime.")
    parser.add_argument(
        "--downscale-max-dim",
        type=int,
        default=0,
        help="0 = full/native resolution (original behavior, matches the paper's protocol). "
        "2000 matches production's resize_image_max_dim default -- resizes BOTH image and mask "
        "identically before patching, so patch coords stay aligned between the two.",
    )
    parser.add_argument(
        "--resize-filter",
        default="lanczos",
        choices=list(RESIZE_FILTERS.keys()),
        help="Resample filter used when --downscale-max-dim > 0. Production always uses lanczos; "
        "other options are for testing whether filter choice (vs. resolution itself) explains accuracy loss.",
    )
    args = parser.parse_args()

    print(f"=== ViT checkpoint: {args.vit_path} (onnx={args.use_onnx}, downscale_max_dim={args.downscale_max_dim}) ===", flush=True)
    backend.load_models(
        args.vit_path,
        "./DCFM-master/best_ep12_Smeasure0.7256.pth",
        use_onnx_flag=args.use_onnx,
    )

    tp = fp = fn = tn = 0
    all_probs = []
    total_patches = 0
    total_rust = 0

    for img_path in sorted(IMAGES_DIR.glob("*")):
        mask_path = MASKS_DIR / f"{img_path.stem}.PNG"
        if not mask_path.exists():
            mask_path = MASKS_DIR / f"{img_path.stem}.png"

        image = Image.open(img_path).convert("RGB")
        mask = Image.open(mask_path)

        if args.downscale_max_dim > 0:
            image = resize_image_max_dim_with_filter(
                image, args.downscale_max_dim, RESIZE_FILTERS[args.resize_filter]
            )
            mask = mask.resize(image.size, Image.NEAREST)

        patches, coords = create_patches_original(image)
        mask_patches = [mask.crop((x, y, x + PATCH_SIZE, y + PATCH_SIZE)) for x, y in coords]
        gt_rust = []
        for mp in mask_patches:
            arr = np.array(mp.convert("L"))
            count = int((arr > GT_BINARIZE_THRESHOLD).sum())
            gt_rust.append(count > RUST_PIXEL_COUNT_THRESHOLD)

        rust_indices, predictions = backend.classify_patches_with_vit(patches, confidence_threshold=0.5)
        all_probs.extend(predictions)
        pred_rust = [False] * len(patches)
        for i in rust_indices:
            pred_rust[i] = True

        img_tp = sum(1 for i in range(len(patches)) if pred_rust[i] and gt_rust[i])
        img_fp = sum(1 for i in range(len(patches)) if pred_rust[i] and not gt_rust[i])
        img_fn = sum(1 for i in range(len(patches)) if not pred_rust[i] and gt_rust[i])
        img_tn = sum(1 for i in range(len(patches)) if not pred_rust[i] and not gt_rust[i])

        n_rust = sum(gt_rust)
        print(
            f"{img_path.name}: total={len(patches)} gt_rust={n_rust} pred_rust={sum(pred_rust)} "
            f"tp={img_tp} fp={img_fp} fn={img_fn} tn={img_tn}"
        )
        tp += img_tp
        fp += img_fp
        fn += img_fn
        tn += img_tn
        total_patches += len(patches)
        total_rust += n_rust

    p = tp / (tp + fp) if (tp + fp) else 0
    r = tp / (tp + fn) if (tp + fn) else 0
    f1 = 2 * p * r / (p + r) if (p + r) else 0
    acc = (tp + tn) / (tp + fp + fn + tn)

    print(f"\nTOTAL: {total_patches} patches, {total_rust} rust, {total_patches - total_rust} non-rust")
    print("Paper reports: 3508 patches (684 rust + 2824 non-rust)")
    print(f"\nOVERALL: precision={p:.3f} recall={r:.3f} f1={f1:.3f} accuracy={acc:.3f}")
    print("prob distribution (min/mean/max):", min(all_probs), sum(all_probs) / len(all_probs), max(all_probs))
    print("Paper reports: precision=0.879 recall=0.787 f1=0.830 accuracy=93.73%")


if __name__ == "__main__":
    main()
