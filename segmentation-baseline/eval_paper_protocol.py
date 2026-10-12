"""
Replicates the evaluation protocol described in Anwar et al., "Segmentation of
Wheat Rust Disease Using Co-Salient Feature Extraction" (AgriEngineering 2025,
the paper this repo's RDM = ViT-base + DCFM pipeline is directly based on), as
closely as reproducible from the paper's own description, to get an
apples-to-apples number against their Table 3/Table 4 headline results
(classifier: P=0.879, R=0.787, F1=0.830, Acc=93.73%; RDM segmentation:
F1=0.638, IoU=0.471).

Differences from eval_mobile_vs_desktop.py's protocol (which evaluates whole
stitched images with 32px-overlap patches, macro-averaged per image):
  - Non-overlapping 224x224 grid patches (paper: "we split these images into
    small patches of 224x224 pixels", no stated overlap) instead of 32px
    overlap + stitching.
  - A patch is labeled "rust" ground truth if it contains >= 150 rust pixels
    (paper Section 3.2's stated threshold), matching the paper's binary
    rust/non-rust patch labeling for both the classifier and RDM evaluation.
  - Metrics are micro-averaged (all patches' pixels pooled into one global
    confusion matrix) across the whole test set, giving one number for the
    whole set — matching the paper's single reported number — rather than
    macro-averaged per image.
  - Reports classifier-only metrics (ViT rust/non-rust decision vs the
    150-pixel-threshold ground truth label) for comparison against Table 3,
    AND end-to-end RDM segmentation metrics for comparison against Table 4.

Uses the same local NWRD/test split as eval_mobile_vs_desktop.py — the
canonical test folder shipped with the public NWRD dataset repo referenced in
both papers, not a home-made split.

Usage: python eval_paper_protocol.py --variant pytorch
       python eval_paper_protocol.py --variant mobile_quantized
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
RESULTS_PATH = REPO_ROOT / "eval_results_paper_protocol.json"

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
}

MASK_PIXEL_THRESHOLD = 127  # grayscale value considered "rust" in the GT mask
RUST_PATCH_PIXEL_COUNT_THRESHOLD = 150  # paper Section 3.2's own threshold
MASK_PRED_THRESHOLD = 0.5  # DCFM sigmoid output binarization threshold


def load_test_pairs():
    pairs = []
    for image_path in sorted(NWRD_TEST_IMAGES.glob("*")):
        mask_path = NWRD_TEST_MASKS / f"{image_path.stem}.png"
        if mask_path.exists():
            pairs.append((image_path, mask_path))
    return pairs


def crop_mask_patches(mask_img: Image.Image, patch_info):
    return [mask_img.crop((x, y, x + w, y + h)) for (x, y, w, h) in patch_info]


def gt_patch_binary(mask_patch: Image.Image) -> np.ndarray:
    arr = np.array(mask_patch.convert("L"))
    return (arr > MASK_PIXEL_THRESHOLD).astype(np.uint8)


def evaluate_variant(name: str, spec: dict, pairs, confidence_threshold: float):
    print(f"\n=== Loading variant: {name} (paper protocol) ===")
    ok = backend.load_models(spec["vit"], spec["dcfm"], use_onnx_flag=spec["use_onnx"])
    if not ok:
        print(f"  Failed to load models for {name}, skipping.")
        return None

    # Segmentation (pixel-level, micro-averaged over the whole test set)
    seg_tp = seg_fp = seg_fn = seg_tn = 0
    # Classifier (patch-level, ViT rust/non-rust decision vs GT patch label)
    cls_tp = cls_fp = cls_fn = cls_tn = 0
    total_patches = 0
    total_gt_rust_patches = 0

    for image_path, mask_path in pairs:
        image = Image.open(image_path).convert("RGB")
        mask_img = Image.open(mask_path)

        patches, patch_info, grid_info = backend.create_patches(
            image, patch_size=224, overlap=0
        )
        mask_patches = crop_mask_patches(mask_img, patch_info)
        gt_binaries = [gt_patch_binary(mp) for mp in mask_patches]
        gt_rust_flags = [b.sum() >= RUST_PATCH_PIXEL_COUNT_THRESHOLD for b in gt_binaries]

        rust_indices, _predictions = backend.classify_patches_with_vit(
            patches, confidence_threshold
        )
        pred_rust_flags = [False] * len(patches)
        for i in rust_indices:
            pred_rust_flags[i] = True

        rust_patches = [patches[i] for i in rust_indices]
        patch_groups = backend.group_rust_patches(rust_patches, max_group_size=12)
        dcfm_masks = backend.run_dcfm_on_groups(patch_groups) if patch_groups else []

        pred_binaries = [np.zeros((224, 224), dtype=np.uint8) for _ in patches]
        for local_i, orig_i in enumerate(rust_indices):
            if local_i < len(dcfm_masks):
                pred_binaries[orig_i] = (dcfm_masks[local_i] > MASK_PRED_THRESHOLD).astype(np.uint8)

        n_rust_here = sum(gt_rust_flags)
        print(
            f"  {image_path.name}: {len(patches)} patches "
            f"({n_rust_here} GT-rust, {len(rust_indices)} ViT-rust)"
        )

        for i in range(len(patches)):
            gt_flat = gt_binaries[i].flatten()
            pred_flat = pred_binaries[i].flatten()
            seg_tp += int(((gt_flat == 1) & (pred_flat == 1)).sum())
            seg_fp += int(((gt_flat == 0) & (pred_flat == 1)).sum())
            seg_fn += int(((gt_flat == 1) & (pred_flat == 0)).sum())
            seg_tn += int(((gt_flat == 0) & (pred_flat == 0)).sum())

            if pred_rust_flags[i] and gt_rust_flags[i]:
                cls_tp += 1
            elif pred_rust_flags[i] and not gt_rust_flags[i]:
                cls_fp += 1
            elif not pred_rust_flags[i] and not gt_rust_flags[i]:
                cls_tn += 1
            else:
                cls_fn += 1

        total_patches += len(patches)
        total_gt_rust_patches += n_rust_here

    def prf(tp, fp, fn):
        p = tp / (tp + fp) if (tp + fp) else 0.0
        r = tp / (tp + fn) if (tp + fn) else 0.0
        f1 = 2 * p * r / (p + r) if (p + r) else 0.0
        return p, r, f1

    seg_p, seg_r, seg_f1 = prf(seg_tp, seg_fp, seg_fn)
    seg_iou = seg_tp / (seg_tp + seg_fp + seg_fn) if (seg_tp + seg_fp + seg_fn) else 0.0

    cls_p, cls_r, cls_f1 = prf(cls_tp, cls_fp, cls_fn)
    cls_acc = (cls_tp + cls_tn) / total_patches if total_patches else 0.0

    return {
        "variant": name,
        "total_patches": total_patches,
        "total_gt_rust_patches": total_gt_rust_patches,
        "total_gt_nonrust_patches": total_patches - total_gt_rust_patches,
        "classifier": {
            "precision": cls_p,
            "recall": cls_r,
            "f1": cls_f1,
            "accuracy": cls_acc,
            "tp": cls_tp,
            "fp": cls_fp,
            "tn": cls_tn,
            "fn": cls_fn,
        },
        "segmentation_rdm": {
            "precision": seg_p,
            "recall": seg_r,
            "f1": seg_f1,
            "iou": seg_iou,
            "tp": seg_tp,
            "fp": seg_fp,
            "fn": seg_fn,
            "tn": seg_tn,
        },
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--confidence-threshold", type=float, default=0.5)
    parser.add_argument(
        "--variants",
        type=str,
        default=",".join(VARIANTS.keys()),
        help=f"Comma-separated subset of {list(VARIANTS.keys())}",
    )
    args = parser.parse_args()

    pairs = load_test_pairs()
    if not pairs:
        print(f"No test image/mask pairs found under {NWRD_TEST_IMAGES} / {NWRD_TEST_MASKS}.")
        return
    print(f"Loaded {len(pairs)} test image/mask pairs from {NWRD_TEST_IMAGES}")

    all_results = {}
    if RESULTS_PATH.exists():
        with open(RESULTS_PATH) as f:
            all_results = json.load(f)

    requested = [v.strip() for v in args.variants.split(",") if v.strip()]
    for name in requested:
        if name not in VARIANTS:
            print(f"Unknown variant '{name}', skipping. Known: {list(VARIANTS.keys())}")
            continue
        all_results[name] = evaluate_variant(name, VARIANTS[name], pairs, args.confidence_threshold)

    print("\n" + "=" * 90)
    print("SUMMARY: paper-protocol replication (micro-averaged over all test patches)")
    print("=" * 90)
    print(f"{'Variant':<20}{'#Patches':>10}{'#GTRust':>10}{'ClsF1':>8}{'ClsAcc':>8}{'SegF1':>8}{'SegIoU':>8}")
    for name, r in all_results.items():
        if r is None:
            print(f"{name:<20}FAILED")
            continue
        print(
            f"{name:<20}{r['total_patches']:>10}{r['total_gt_rust_patches']:>10}"
            f"{r['classifier']['f1']:>8.4f}{r['classifier']['accuracy']:>8.4f}"
            f"{r['segmentation_rdm']['f1']:>8.4f}{r['segmentation_rdm']['iou']:>8.4f}"
        )
    print(
        "\nPaper reference: classifier F1=0.830, Acc=93.73% (Table 3); "
        "RDM (ViT+DCFM) segmentation F1=0.638, IoU=0.471 (Table 4)"
    )

    with open(RESULTS_PATH, "w") as f:
        json.dump(all_results, f, indent=2, default=str)
    print(f"\nFull results written to {RESULTS_PATH}")


if __name__ == "__main__":
    main()
