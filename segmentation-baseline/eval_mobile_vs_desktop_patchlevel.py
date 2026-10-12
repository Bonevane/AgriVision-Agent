"""
Patch-level counterpart to eval_mobile_vs_desktop.py.

eval_mobile_vs_desktop.py compares the FULL STITCHED prediction image (after
stitch_patches() blends overlapping patch outputs back together) against the
full ground-truth mask. That stitching/blending step is a real source of
distortion not present in the paper's own protocol (or in
eval_table4_rdm.py's Table 4 reproduction), which compares each patch
directly to its corresponding ground-truth crop with no stitching involved.

This script keeps the same variant/downscale sweep and the same production
patch grid (create_patches with overlap=32, the actual default the desktop
app and mobile agent use -- NOT the paper's non-overlapping grid, since the
point here is to evaluate the real serving pipeline's patches, not
reproduce the paper), but pools TP/FP/FN/TN directly over patches -- no
stitching step at all.

Usage:
  python -u eval_mobile_vs_desktop_patchlevel.py --variants mobile_quantized --downscale-max-dim 2000
  python -u eval_mobile_vs_desktop_patchlevel.py --variants full_precision,pytorch --downscale-max-dim 0
"""

import argparse
import json
from pathlib import Path

import numpy as np
from PIL import Image

import server_onnx as backend

REPO_ROOT = Path(__file__).parent
NWRD_TEST_IMAGES = REPO_ROOT.parent / "data" / "nwrd" / "test" / "images"
NWRD_TEST_MASKS = REPO_ROOT.parent / "data" / "nwrd" / "test" / "masks"
RESULTS_PATH = REPO_ROOT / "eval_results_mobile_vs_desktop_patchlevel.json"

VARIANTS = {
    "full_precision": {
        "vit": str(REPO_ROOT / "onnx_models" / "vit_model.onnx"),
        "dcfm": str(REPO_ROOT / "onnx_models" / "dcfm_model_dynamic.onnx"),
        "use_onnx": True,
    },
    "mobile_quantized": {
        "vit": str(REPO_ROOT / "onnx_models" / "vit_model_quantized_mobile.onnx"),
        "dcfm": str(REPO_ROOT / "onnx_models" / "dcfm_model_dynamic_quantized_mobile.onnx"),
        "use_onnx": True,
    },
    "pytorch": {
        "vit": str(REPO_ROOT / "crossvit" / "nwrdf_15.pth"),
        "dcfm": str(REPO_ROOT / "DCFM-master" / "best_ep12_Smeasure0.7256.pth"),
        "use_onnx": False,
    },
    "pytorch_smoke_retrain": {
        "vit": str(REPO_ROOT / "crossvit" / "smoke_test_2img_1epoch.pth"),
        "dcfm": str(REPO_ROOT / "DCFM-master" / "best_ep12_Smeasure0.7256.pth"),
        "use_onnx": False,
    },
}

MASK_THRESHOLD = 127
MASK_PRED_THRESHOLD = 0.5


def load_test_pairs():
    pairs = []
    for image_path in sorted(NWRD_TEST_IMAGES.glob("*")):
        mask_path = NWRD_TEST_MASKS / f"{image_path.stem}.png"
        if mask_path.exists():
            pairs.append((image_path, mask_path))
    return pairs


def prf(tp, fp, fn):
    p = tp / (tp + fp) if (tp + fp) else 0.0
    r = tp / (tp + fn) if (tp + fn) else 0.0
    f1 = 2 * p * r / (p + r) if (p + r) else 0.0
    return p, r, f1


def evaluate_variant(name, spec, pairs, confidence_threshold, downscale_max_dim):
    print(f"\n=== Loading variant: {name} (downscale_max_dim={downscale_max_dim}, patch-level) ===", flush=True)
    ok = backend.load_models(spec["vit"], spec["dcfm"], use_onnx_flag=spec["use_onnx"])
    if not ok:
        print(f"  Failed to load models for {name}, skipping.")
        return None

    total_tp = total_fp = total_fn = total_tn = 0
    total_patches = 0
    total_gt_rust_patches = 0

    for image_path, mask_path in pairs:
        image = Image.open(image_path).convert("RGB")
        mask = Image.open(mask_path).convert("L")

        inference_input = image
        if downscale_max_dim > 0:
            inference_input = backend.resize_image_max_dim(image, downscale_max_dim)

        # Resize GT mask to match the (possibly downscaled) inference resolution
        # so patch coordinates line up 1:1 with the mask crop for each patch.
        if mask.size != inference_input.size:
            mask_resized = mask.resize(inference_input.size, Image.NEAREST)
        else:
            mask_resized = mask

        patches, patch_info, grid_info = backend.create_patches(inference_input, patch_size=224, overlap=32)
        mask_patches = [mask_resized.crop((x, y, x + w, y + h)) for (x, y, w, h) in patch_info]
        gt_binaries = [(np.array(mp) > MASK_THRESHOLD).astype(np.uint8) for mp in mask_patches]

        rust_indices, _predictions = backend.classify_patches_with_vit(patches, confidence_threshold)
        rust_patches = [patches[i] for i in rust_indices]
        patch_groups = backend.group_rust_patches(rust_patches, max_group_size=12)
        dcfm_masks = backend.run_dcfm_on_groups(patch_groups) if patch_groups else []

        pred_binaries = [np.zeros((224, 224), dtype=np.uint8) for _ in patches]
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

        img_p, img_r, img_f1 = prf(img_tp, img_fp, img_fn)
        img_iou = img_tp / (img_tp + img_fp + img_fn) if (img_tp + img_fp + img_fn) else 0.0
        n_gt_rust = sum(1 for b in gt_binaries if b.sum() > 150)

        print(
            f"  {image_path.name} ({inference_input.size[0]}x{inference_input.size[1]}, {len(patches)} patches, "
            f"{n_gt_rust} gt-rust, {len(rust_indices)} vit-rust): "
            f"P={img_p:.3f} R={img_r:.3f} F1={img_f1:.3f} IoU={img_iou:.3f}",
            flush=True,
        )

        total_tp += img_tp
        total_fp += img_fp
        total_fn += img_fn
        total_tn += img_tn
        total_patches += len(patches)
        total_gt_rust_patches += n_gt_rust

    p, r, f1 = prf(total_tp, total_fp, total_fn)
    iou = total_tp / (total_tp + total_fp + total_fn) if (total_tp + total_fp + total_fn) else 0.0

    return {
        "variant": name,
        "downscale_max_dim": downscale_max_dim,
        "total_patches": total_patches,
        "total_gt_rust_patches": total_gt_rust_patches,
        "precision": p,
        "recall": r,
        "f1": f1,
        "iou": iou,
        "tp": total_tp,
        "fp": total_fp,
        "fn": total_fn,
        "tn": total_tn,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--confidence-threshold", type=float, default=0.5)
    parser.add_argument("--variants", type=str, default=",".join(VARIANTS.keys()))
    parser.add_argument("--downscale-max-dim", type=int, default=0)
    args = parser.parse_args()

    pairs = load_test_pairs()
    print(f"Loaded {len(pairs)} test image/mask pairs.", flush=True)

    all_results = {}
    if RESULTS_PATH.exists():
        with open(RESULTS_PATH) as f:
            all_results = json.load(f)

    requested = [v.strip() for v in args.variants.split(",") if v.strip()]
    for name in requested:
        if name not in VARIANTS:
            print(f"Unknown variant '{name}', skipping.")
            continue
        key = f"{name}__downscale{args.downscale_max_dim}"
        all_results[key] = evaluate_variant(
            name, VARIANTS[name], pairs, args.confidence_threshold, args.downscale_max_dim
        )

    print("\n" + "=" * 80, flush=True)
    print("SUMMARY (patch-level, pooled across all patches, no stitching)", flush=True)
    print("=" * 80, flush=True)
    for key, r in all_results.items():
        if r is None:
            print(f"{key}: FAILED")
            continue
        print(f"{key}: P={r['precision']:.4f} R={r['recall']:.4f} F1={r['f1']:.4f} IoU={r['iou']:.4f} "
              f"(patches={r['total_patches']}, gt_rust={r['total_gt_rust_patches']})")

    with open(RESULTS_PATH, "w") as f:
        json.dump(all_results, f, indent=2, default=str)
    print(f"\nFull results written to {RESULTS_PATH}", flush=True)


if __name__ == "__main__":
    main()
