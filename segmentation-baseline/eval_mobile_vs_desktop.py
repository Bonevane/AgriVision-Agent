"""
Compares model variants on the real, locally-available NWRD test set
(../data/nwrd/test/{images,masks}), reusing server_onnx.py's actual production
inference pipeline (load_models/inference_image) rather than reimplementing
classify+segment+stitch — this evaluates the exact same code path serving
the desktop app/mobile agent, just pointed at different model files and
(optionally) a different input resolution, so results reflect real
quantization/downscale impact rather than a second, possibly-diverging
implementation.

Variants (--variants, comma-separated, default all three):
  full_precision    ONNX export, unquantized (server_onnx.py's own default
                    combo when NOT run with --onnx, minus the ViT quant)
  mobile_quantized  the exact ONNX files bundled in
                    wheat_agent_mobile/assets/models/
  pytorch           the original .pth checkpoints, no ONNX conversion at
                    all — isolates whether ONNX export itself (independent
                    of quantization) changes anything

Downscale ablation (--downscale-max-dim, default 0 = off):
  The real backend route handlers (server_onnx.py's /classify, /segment,
  /segment_batch) call resize_image_max_dim(image, max_dim=2000) BEFORE
  inference_image() — matching wheat_agent_mobile's own maxDim=2000 default
  in RustPipeline.run(). inference_image() itself does NOT downscale
  despite having a max_dim parameter (it's only used for cache-key
  purposes), so calling it directly (as this script's first run did)
  evaluates full-resolution input, not what the real app actually sees.
  Pass --downscale-max-dim 2000 to match production; 0 keeps the original
  full-resolution behavior for comparison.

Two things measured per (variant, downscale) combination:
  - Segmentation quality (precision/recall/F1/IoU) of the predicted rust
    mask against the ground-truth mask, computed only on images where the
    ground truth actually contains rust (an all-healthy image scored
    against an all-zero prediction has no well-defined precision/recall).
  - Rust/no-rust classification accuracy, using "ground-truth mask has any
    rust pixel" as the label and stats['rust_patches'] > 0 (the same
    signal our mobile agent's analyze_wheat_image tool reports as
    rust_detected) as the prediction — because the NWRD test set has no
    separate classification-labeled split (crossvit/test.py references an
    "EF_test/calssification" folder that isn't present in this repo, only
    on the original lab machine), so this is a mask-derived label, not the
    same one crossvit/test.py's own eval used.

Usage:
  python eval_mobile_vs_desktop.py --variants full_precision,mobile_quantized --downscale-max-dim 2000
  python eval_mobile_vs_desktop.py --variants pytorch --downscale-max-dim 0

Each run merges its results into eval_results_mobile_vs_desktop.json (keyed
by "{variant}__downscale{N}") so separate invocations accumulate into one
file, and prints a summary table over every combination present so far.
"""

import argparse
import json
import time
from pathlib import Path

import numpy as np
from PIL import Image
from sklearn.metrics import f1_score, jaccard_score, precision_score, recall_score

import server_onnx as backend

REPO_ROOT = Path(__file__).parent
NWRD_TEST_IMAGES = REPO_ROOT.parent / "data" / "nwrd" / "test" / "images"
NWRD_TEST_MASKS = REPO_ROOT.parent / "data" / "nwrd" / "test" / "masks"
RESULTS_PATH = REPO_ROOT / "eval_results_mobile_vs_desktop.json"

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

MASK_THRESHOLD = 127


def load_test_pairs():
    pairs = []
    for image_path in sorted(NWRD_TEST_IMAGES.glob("*")):
        mask_path = NWRD_TEST_MASKS / f"{image_path.stem}.png"
        if mask_path.exists():
            pairs.append((image_path, mask_path))
    return pairs


def binarize_mask(pil_mask: Image.Image, size) -> np.ndarray:
    if pil_mask.size != size:
        pil_mask = pil_mask.resize(size, Image.NEAREST)
    arr = np.array(pil_mask.convert("L"))
    return (arr > MASK_THRESHOLD).astype(np.uint8)


def evaluate_variant(name: str, spec: dict, pairs, confidence_threshold: float, downscale_max_dim: int):
    print(f"\n=== Loading variant: {name} (downscale_max_dim={downscale_max_dim}) ===")
    ok = backend.load_models(spec["vit"], spec["dcfm"], use_onnx_flag=spec["use_onnx"])
    if not ok:
        print(f"  Failed to load models for {name}, skipping.")
        return None

    seg_precisions, seg_recalls, seg_f1s, seg_ious = [], [], [], []
    tp = fp = tn = fn = 0
    inference_times = []
    n_rust_images = 0

    for image_path, mask_path in pairs:
        image = Image.open(image_path).convert("RGB")
        # Ground truth is compared at the ORIGINAL image resolution
        # regardless of downscaling — the predicted mask is resized back up
        # to original size below, matching how the real app/backend present
        # results to the user (an overlay at the original photo's size).
        gt_binary = binarize_mask(Image.open(mask_path), image.size)
        gt_has_rust = bool(gt_binary.max() > 0)

        inference_input = image
        if downscale_max_dim > 0:
            inference_input = backend.resize_image_max_dim(image, downscale_max_dim)

        start = time.time()
        pred_pil, stats = backend.inference_image(
            inference_input, confidence_threshold=confidence_threshold
        )
        elapsed = time.time() - start
        inference_times.append(elapsed)

        pred_has_rust = stats["rust_patches"] > 0

        seg_note = ""
        if gt_has_rust:
            n_rust_images += 1
            pred_binary = binarize_mask(pred_pil, image.size)
            gt_flat, pred_flat = gt_binary.flatten(), pred_binary.flatten()
            seg_precisions.append(precision_score(gt_flat, pred_flat, zero_division=0))
            seg_recalls.append(recall_score(gt_flat, pred_flat, zero_division=0))
            seg_f1s.append(f1_score(gt_flat, pred_flat, zero_division=0))
            seg_ious.append(jaccard_score(gt_flat, pred_flat, zero_division=0))
            seg_note = f"seg_f1={seg_f1s[-1]:.3f} iou={seg_ious[-1]:.3f}"
        else:
            seg_note = "no rust in ground truth, seg metrics skipped"

        if pred_has_rust and gt_has_rust:
            tp += 1
        elif pred_has_rust and not gt_has_rust:
            fp += 1
        elif not pred_has_rust and not gt_has_rust:
            tn += 1
        else:
            fn += 1

        print(
            f"  {image_path.name} ({inference_input.size[0]}x{inference_input.size[1]}): {seg_note} "
            f"pred_rust={pred_has_rust} gt_rust={gt_has_rust} time={elapsed:.2f}s"
        )

    cls_precision = tp / (tp + fp) if (tp + fp) else 0.0
    cls_recall = tp / (tp + fn) if (tp + fn) else 0.0
    cls_f1 = (
        2 * cls_precision * cls_recall / (cls_precision + cls_recall)
        if (cls_precision + cls_recall)
        else 0.0
    )
    cls_accuracy = (tp + tn) / len(pairs) if pairs else 0.0

    return {
        "variant": name,
        "downscale_max_dim": downscale_max_dim,
        "n_images": len(pairs),
        "n_images_with_rust_in_gt": n_rust_images,
        "segmentation": {
            "precision": float(np.mean(seg_precisions)) if seg_precisions else None,
            "recall": float(np.mean(seg_recalls)) if seg_recalls else None,
            "f1": float(np.mean(seg_f1s)) if seg_f1s else None,
            "iou": float(np.mean(seg_ious)) if seg_ious else None,
        },
        "classification": {
            "precision": cls_precision,
            "recall": cls_recall,
            "f1": cls_f1,
            "accuracy": cls_accuracy,
            "tp": tp,
            "fp": fp,
            "tn": tn,
            "fn": fn,
        },
        "avg_inference_time_sec": float(np.mean(inference_times)),
    }


def print_summary(results: dict):
    print("\n" + "=" * 100)
    print("SUMMARY: all variant/downscale combinations run so far")
    print("=" * 100)
    header = f"{'Combination':<38}{'SegF1':>8}{'SegIoU':>8}{'ClsAcc':>8}{'AvgTime(s)':>12}"
    print(header)
    for key, r in results.items():
        if r is None:
            print(f"{key:<38}FAILED TO LOAD")
            continue
        seg_f1 = r["segmentation"]["f1"]
        seg_iou = r["segmentation"]["iou"]
        seg_f1_s = f"{seg_f1:.4f}" if seg_f1 is not None else "n/a"
        seg_iou_s = f"{seg_iou:.4f}" if seg_iou is not None else "n/a"
        print(
            f"{key:<38}{seg_f1_s:>8}{seg_iou_s:>8}"
            f"{r['classification']['accuracy']:>8.4f}{r['avg_inference_time_sec']:>12.1f}"
        )
    any_r = next((r for r in results.values() if r is not None), None)
    if any_r:
        print(
            f"\n({any_r['n_images']} test images, "
            f"{any_r['n_images_with_rust_in_gt']} contain rust in ground truth — "
            "segmentation metrics averaged over those only)"
        )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--confidence-threshold", type=float, default=0.5)
    parser.add_argument(
        "--variants",
        type=str,
        default=",".join(VARIANTS.keys()),
        help=f"Comma-separated subset of {list(VARIANTS.keys())}",
    )
    parser.add_argument(
        "--downscale-max-dim",
        type=int,
        default=0,
        help="0 = full resolution (original behavior). 2000 matches production default.",
    )
    parser.add_argument(
        "--vit-path",
        type=str,
        default=None,
        help="Override the 'pytorch' variant's ViT checkpoint (e.g. a freshly retrained .pth). "
        "Ignored for the onnx-based variants.",
    )
    args = parser.parse_args()

    if args.vit_path:
        VARIANTS["pytorch"]["vit"] = args.vit_path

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
        key = f"{name}__downscale{args.downscale_max_dim}"
        all_results[key] = evaluate_variant(
            name, VARIANTS[name], pairs, args.confidence_threshold, args.downscale_max_dim
        )

    print_summary(all_results)

    with open(RESULTS_PATH, "w") as f:
        json.dump(all_results, f, indent=2, default=str)
    print(f"\nFull results written to {RESULTS_PATH}")


if __name__ == "__main__":
    main()
