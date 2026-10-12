"""
Reproduces Table 4's RDM (ViT_base + DCFM) row from Anwar et al., "Segmentation
of Wheat Rust Disease Using Co-Salient Feature Extraction" (AgriEngineering
2025), using the SAME patch-generation protocol already verified against the
paper's Table 1 counts (3508 total / 684 rust / 2824 non-rust) in
eval_true_protocol.py:
  - Non-overlapping 224x224 grid patches, incomplete boundary patches
    discarded (matches dataset_preprocessing.ipynb's create_patches loop
    exactly, confirmed by exact patch-count match).
  - GT rust-patch label: > 150 rust pixels (grayscale > 150), strict,
    matching the notebook's rust_threshold logic.
  - Test images: ../data/nwrd/test (confirmed to reproduce the paper's Table 1
    counts; ../data/nwrdf/test does NOT -- see conversation).

Pipeline (paper Algorithm 1 / Section 3.3):
  1. Classify every patch with the fixed ViT (server_onnx.py's do_rescale
     bug fixed -- raw PIL patches were being fed to the processor with
     do_rescale=False, producing out-of-range pixel values).
  2. Group ViT-predicted-rust patches into groups of <=12.
  3. Run DCFM on each group; sigmoid + 0.5 threshold.
  4. Non-rust-classified patches get an all-zero (non-rust) prediction.
  5. Pool TP/FP/FN/TN over every pixel of every patch in the whole test set
     (micro-averaged, single global confusion matrix) -- matching how
     Table 3's classifier confusion-matrix counts sum to exactly 3508,
     which is the paper's own single-number-per-test-set convention.

Paper reference: RDM (ViT_base+DCFM) F1=0.638, IoU=0.471 (Table 4).
Note: the local crossvit/nwrdf_15.pth ViT checkpoint has already been shown
NOT to reproduce Table 3 (P=0.299 R=0.620 F1=0.404 vs paper's 0.879/0.787/
0.830) -- almost certainly a different training run than the one behind the
published numbers. This script measures what the *current* pipeline
(corrected code, available checkpoints) actually produces end-to-end, which
necessarily inherits that classifier's behavior.

Usage: python -u eval_table4_rdm.py
"""

import argparse
import sys
from pathlib import Path

import numpy as np
from PIL import Image

import server_onnx as backend

REPO_ROOT = Path(__file__).parent
ORIGINAL_CWD = Path.cwd()
IMAGES_DIR = REPO_ROOT.parent / "data" / "nwrd" / "test" / "images"
MASKS_DIR = REPO_ROOT.parent / "data" / "nwrd" / "test" / "masks"

sys.path.insert(0, str(REPO_ROOT.parent / "lightweight-models" / "eval"))
from classifier_backend import load_onnx_classifier, classify_patches_onnx  # noqa: E402

PATCH_SIZE = 224
GT_BINARIZE_THRESHOLD = 150
RUST_PIXEL_COUNT_THRESHOLD = 150
MASK_PRED_THRESHOLD = 0.5
CONFIDENCE_THRESHOLD = 0.5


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


def desaturate_patch(patch: Image.Image) -> Image.Image:
    """Strips hue/saturation, keeping only luminance -- replicated back to 3
    channels so model input shape/normalization are unaffected. Used to test
    whether a model's accuracy collapses without color, i.e. whether it's
    effectively just a hue detector."""
    return patch.convert("L").convert("RGB")


def shift_hue_rust_region(patch: Image.Image, gt_binary: np.ndarray, degrees: float) -> Image.Image:
    """Rotates hue by `degrees` for ONLY the ground-truth rust pixels, leaving
    every other pixel at full original color -- same surgical scope as
    desaturate_rust_region, but recoloring instead of desaturating. Uses PIL's
    native HSV mode (fast, C-implemented) rather than a per-pixel Python loop.
    Tests whether recoloring the rust region away from its characteristic hue
    is enough to flip the model's decision, not just degrade it."""
    hsv = np.array(patch.convert("HSV"))
    shift = int(round(degrees / 360.0 * 255))
    hsv_shifted = hsv.copy()
    hsv_shifted[..., 0] = (hsv_shifted[..., 0].astype(np.int16) + shift) % 256
    shifted_rgb = np.array(Image.fromarray(hsv_shifted, mode="HSV").convert("RGB"))
    patch_arr = np.array(patch)
    mask = gt_binary.astype(bool)
    out = patch_arr.copy()
    out[mask] = shifted_rgb[mask]
    return Image.fromarray(out)


def desaturate_rust_region(patch: Image.Image, gt_binary: np.ndarray) -> Image.Image:
    """Desaturates ONLY the ground-truth rust pixels, leaving every other
    pixel (background, non-rust leaf tissue) at full color. More surgical
    than whole-patch desaturation: tests whether the model is keying off the
    rust region's own hue specifically, vs. some more diffuse whole-patch
    color statistic (lighting, overall leaf color cast, etc.) unrelated to
    where the rust actually is. GT is used only to pick which pixels to
    desaturate for this counterfactual -- it is never given to the model."""
    patch_arr = np.array(patch)
    gray_arr = np.array(patch.convert("L").convert("RGB"))
    mask = gt_binary.astype(bool)
    out = patch_arr.copy()
    out[mask] = gray_arr[mask]
    return Image.fromarray(out)


def create_patches_original(image: Image.Image):
    """Matches dataset_preprocessing.ipynb's create_patches() exactly."""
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
    parser.add_argument("--use-onnx", action="store_true", help="Load both ViT and DCFM as ONNX (backend.load_models doesn't support mixing formats).")
    parser.add_argument(
        "--dcfm-path",
        default=None,
        help="Defaults to the PyTorch DCFM checkpoint, or the existing ONNX DCFM export when --use-onnx is set "
        "(DCFM itself isn't being retrained, so its ONNX export from the old checkpoint is still valid).",
    )
    parser.add_argument(
        "--downscale-max-dim",
        type=int,
        default=0,
        help="0 = full/native resolution (matches the paper's protocol). 2000 matches production's "
        "resize_image_max_dim default -- resizes BOTH image and mask identically before patching.",
    )
    parser.add_argument(
        "--resize-filter",
        default="lanczos",
        choices=list(RESIZE_FILTERS.keys()),
        help="Resample filter used when --downscale-max-dim > 0. Production always uses lanczos.",
    )
    parser.add_argument(
        "--classifier-onnx",
        default=None,
        help="Path to an alternative classifier's ONNX export (e.g. ViT-Tiny) to use INSTEAD of "
        "the default ViT-base classify step. Requires --classifier-timm-model too. DCFM is still "
        "loaded via --vit-path/--dcfm-path as usual -- only the classify step is swapped.",
    )
    parser.add_argument(
        "--classifier-timm-model",
        default=None,
        help="timm model name for --classifier-onnx (e.g. vit_tiny_patch16_224.augreg_in21k_ft_in1k).",
    )
    parser.add_argument(
        "--desaturate",
        action="store_true",
        help="Shorthand for --desaturate-classifier AND --desaturate-segmenter (both stages).",
    )
    parser.add_argument(
        "--desaturate-classifier",
        action="store_true",
        help="Strip hue/saturation from patches before the classify step only (segment step still "
        "sees full color). Isolates whether the classifier specifically depends on hue.",
    )
    parser.add_argument(
        "--desaturate-segmenter",
        action="store_true",
        help="Strip hue/saturation from patches before the segment step only (classify step still "
        "sees full color). Isolates whether DCFM specifically depends on hue.",
    )
    parser.add_argument(
        "--desaturate-rust-region",
        action="store_true",
        help="Desaturate ONLY the ground-truth rust pixels within each patch (both classify and "
        "segment stages), leaving everything else full color. More surgical than whole-patch "
        "desaturation -- tests whether the model keys off the rust region's own hue specifically, "
        "vs. diffuse whole-patch color. Mutually exclusive with the other --desaturate* flags.",
    )
    parser.add_argument(
        "--hue-shift-rust-region",
        type=float,
        default=None,
        help="Rotate hue by this many degrees for ONLY the ground-truth rust pixels (both classify "
        "and segment stages), leaving everything else full color -- e.g. 180 for the complementary "
        "color. Tests recoloring rather than desaturating. Mutually exclusive with --desaturate*.",
    )
    args = parser.parse_args()
    desat_classifier = args.desaturate or args.desaturate_classifier
    desat_segmenter = args.desaturate or args.desaturate_segmenter

    dcfm_path = args.dcfm_path
    if dcfm_path is None:
        dcfm_path = (
            "./onnx_models/dcfm_model_dynamic.onnx" if args.use_onnx
            else "./DCFM-master/best_ep12_Smeasure0.7256.pth"
        )

    print(
        f"Loading models (onnx={args.use_onnx}, corrected do_rescale)... "
        f"vit={args.vit_path} dcfm={dcfm_path} downscale_max_dim={args.downscale_max_dim}",
        flush=True,
    )
    ok = backend.load_models(
        args.vit_path,
        dcfm_path,
        use_onnx_flag=args.use_onnx,
    )
    if not ok:
        print("Failed to load models.")
        sys.exit(1)

    alt_classifier = None
    if args.classifier_onnx:
        if not args.classifier_timm_model:
            print("--classifier-onnx requires --classifier-timm-model.")
            sys.exit(1)
        classifier_onnx_path = (ORIGINAL_CWD / args.classifier_onnx).resolve()
        print(f"Loading alternative classifier (fixed resize/crop transform): "
              f"{args.classifier_timm_model} <- {classifier_onnx_path}", flush=True)
        session, transform = load_onnx_classifier(str(classifier_onnx_path), args.classifier_timm_model)
        alt_classifier = (session, transform)

    seg_tp = seg_fp = seg_fn = seg_tn = 0
    total_patches = 0
    total_gt_rust = 0
    total_vit_rust = 0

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

        gt_binaries = []
        gt_rust_flags = []
        for mp in mask_patches:
            arr = np.array(mp.convert("L"))
            binary = (arr > GT_BINARIZE_THRESHOLD).astype(np.uint8)
            gt_binaries.append(binary)
            gt_rust_flags.append(int(binary.sum()) > RUST_PIXEL_COUNT_THRESHOLD)

        if args.desaturate_rust_region:
            rust_region_patches = [desaturate_rust_region(p, gb) for p, gb in zip(patches, gt_binaries)]
            classify_patches = rust_region_patches
            segment_patches = rust_region_patches
        elif args.hue_shift_rust_region is not None:
            rust_region_patches = [
                shift_hue_rust_region(p, gb, args.hue_shift_rust_region) for p, gb in zip(patches, gt_binaries)
            ]
            classify_patches = rust_region_patches
            segment_patches = rust_region_patches
        else:
            classify_patches = [desaturate_patch(p) for p in patches] if desat_classifier else patches
            segment_patches = [desaturate_patch(p) for p in patches] if desat_segmenter else patches

        if alt_classifier:
            session, transform = alt_classifier
            rust_indices, _predictions = classify_patches_onnx(
                classify_patches, session, transform, CONFIDENCE_THRESHOLD
            )
        else:
            rust_indices, _predictions = backend.classify_patches_with_vit(
                classify_patches, CONFIDENCE_THRESHOLD
            )

        rust_patches = [segment_patches[i] for i in rust_indices]
        patch_groups = backend.group_rust_patches(rust_patches, max_group_size=12)
        dcfm_masks = backend.run_dcfm_on_groups(patch_groups) if patch_groups else []

        pred_binaries = [np.zeros((PATCH_SIZE, PATCH_SIZE), dtype=np.uint8) for _ in patches]
        for local_i, orig_i in enumerate(rust_indices):
            if local_i < len(dcfm_masks):
                pred_binaries[orig_i] = (dcfm_masks[local_i] > MASK_PRED_THRESHOLD).astype(np.uint8)

        img_tp = img_fp = img_fn = img_tn = 0
        for i in range(len(patches)):
            gt_flat = gt_binaries[i].flatten()
            pred_flat = pred_binaries[i].flatten()
            img_tp += int(((gt_flat == 1) & (pred_flat == 1)).sum())
            img_fp += int(((gt_flat == 0) & (pred_flat == 1)).sum())
            img_fn += int(((gt_flat == 1) & (pred_flat == 0)).sum())
            img_tn += int(((gt_flat == 0) & (pred_flat == 0)).sum())

        n_gt_rust_patches = sum(gt_rust_flags)
        print(
            f"{img_path.name}: patches={len(patches)} gt_rust_patches={n_gt_rust_patches} "
            f"vit_rust_patches={len(rust_indices)} groups={len(patch_groups)} "
            f"| pixel tp={img_tp} fp={img_fp} fn={img_fn} tn={img_tn}",
            flush=True,
        )

        seg_tp += img_tp
        seg_fp += img_fp
        seg_fn += img_fn
        seg_tn += img_tn
        total_patches += len(patches)
        total_gt_rust += n_gt_rust_patches
        total_vit_rust += len(rust_indices)

    p = seg_tp / (seg_tp + seg_fp) if (seg_tp + seg_fp) else 0.0
    r = seg_tp / (seg_tp + seg_fn) if (seg_tp + seg_fn) else 0.0
    f1 = 2 * p * r / (p + r) if (p + r) else 0.0
    iou = seg_tp / (seg_tp + seg_fp + seg_fn) if (seg_tp + seg_fp + seg_fn) else 0.0

    print(f"\nTOTAL: {total_patches} patches, {total_gt_rust} GT-rust, "
          f"{total_vit_rust} ViT-predicted-rust", flush=True)
    print("Paper reports: 3508 patches (684 rust + 2824 non-rust)", flush=True)
    print(f"\nOVERALL (pixel-level, micro-averaged over whole test set):", flush=True)
    print(f"  precision={p:.4f} recall={r:.4f} f1={f1:.4f} iou={iou:.4f}", flush=True)
    print(f"  tp={seg_tp} fp={seg_fp} fn={seg_fn} tn={seg_tn}", flush=True)
    print("\nPaper reports (Table 4, RDM = ViT_base+DCFM): F1=0.638, IoU=0.471", flush=True)


if __name__ == "__main__":
    main()
