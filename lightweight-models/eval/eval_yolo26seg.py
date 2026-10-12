"""
Scores a YOLO26-seg checkpoint on NWRD/test using the SAME protocol as
segmentation-baseline/eval_table4_rdm.py (the verified Table 4 reproduction),
so results are directly comparable to DCFM's numbers:
  - Same patch grid (create_patches_original, boundary patches discarded)
  - Same GT threshold (>150)
  - Same classify-first step (server_onnx.py's verified load_models /
    classify_patches_with_vit call chain -- see
    ../../feedback_verified_scripts_only.md-equivalent project memory)
  - Same scoring: pixel-level TP/FP/FN/TN pooled (micro-averaged) over the
    WHOLE test set, not per-image then averaged.

The only thing that changes vs. eval_table4_rdm.py: DCFM's group-based
step (group_rust_patches / run_dcfm_on_groups) is replaced with a plain
one-patch-at-a-time YOLO26-seg call, since none of the lightweight
candidates need or use DCFM's cross-patch grouping mechanism (see
conversation: DCFM is fundamentally a multi-image co-saliency model, the
candidates are all single-image segmenters).

Usage:
    python eval_yolo26seg.py --yolo-weights ./segmentation/yolo26seg/runs/smoke_test/weights/best.pt
"""

import argparse
import os
import sys
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

LIGHTWEIGHT_MODELS_ROOT = Path(__file__).resolve().parents[1]
RESEARCH_ROOT = LIGHTWEIGHT_MODELS_ROOT.parent
WHEAT_AGENT_BACKEND = RESEARCH_ROOT / "segmentation-baseline"
ORIGINAL_CWD = Path.cwd()  # captured before the chdir below -- relative CLI args (e.g. --yolo-weights)
                           # are resolved against THIS, not the post-chdir segmentation-baseline cwd.

sys.path.insert(0, str(LIGHTWEIGHT_MODELS_ROOT / "data"))
from nwrd_patch_dataset import create_patches_original, PATCH_SIZE, GT_BINARIZE_THRESHOLD, RUST_PIXEL_COUNT_THRESHOLD  # noqa: E402

sys.path.insert(0, str(LIGHTWEIGHT_MODELS_ROOT / "eval"))
from classifier_backend import load_onnx_classifier, classify_patches_onnx  # noqa: E402

# server_onnx.py has relative-path assumptions (model paths like
# "./crossvit/..."), so we chdir into segmentation-baseline to exactly match
# how the verified eval scripts (eval_true_protocol.py / eval_table4_rdm.py)
# are actually run, rather than risk an unverified variation.
os.chdir(WHEAT_AGENT_BACKEND)
sys.path.insert(0, str(WHEAT_AGENT_BACKEND))
import server_onnx as backend  # noqa: E402

from ultralytics import YOLO  # noqa: E402

IMAGES_DIR = RESEARCH_ROOT / "data" / "nwrd" / "test" / "images"
MASKS_DIR = RESEARCH_ROOT / "data" / "nwrd" / "test" / "masks"
MASK_PRED_THRESHOLD = 0.5
CONFIDENCE_THRESHOLD = 0.5

# Verbatim scaling math from segmentation-baseline/server_onnx.py's
# resize_image_max_dim -- the verified mechanism behind Status.md's existing
# 2000px-vs-3000px DCFM/ViT comparison. Production always uses LANCZOS.
def desaturate_patch(patch: Image.Image) -> Image.Image:
    """Strips hue/saturation, keeping only luminance -- replicated back to 3
    channels so model input shape/normalization are unaffected. Used to test
    whether a model's accuracy collapses without color, i.e. whether it's
    effectively just a hue detector."""
    return patch.convert("L").convert("RGB")


def resize_image_max_dim(image: Image.Image, max_dim: int) -> Image.Image:
    width, height = image.size
    current_max = max(width, height)
    if current_max <= max_dim:
        return image
    scale = max_dim / current_max
    new_width, new_height = int(width * scale), int(height * scale)
    return image.resize((new_width, new_height), Image.LANCZOS)


def run_yolo_on_patch(yolo_model, patch_image: Image.Image) -> np.ndarray:
    """Returns a (PATCH_SIZE, PATCH_SIZE) uint8 binary mask -- the UNION of
    every detected instance mask, since our ground truth is a single
    rust/no-rust mask, not per-instance. A patch with zero detections
    correctly yields an all-zero (non-rust) prediction."""
    results = yolo_model.predict(patch_image, imgsz=PATCH_SIZE, verbose=False)
    r = results[0]
    if r.masks is None or len(r.masks) == 0:
        return np.zeros((PATCH_SIZE, PATCH_SIZE), dtype=np.uint8)

    masks = r.masks.data.cpu().numpy()  # (n_instances, h, w) -- h,w may not exactly equal PATCH_SIZE
    union = np.any(masks > MASK_PRED_THRESHOLD, axis=0).astype(np.uint8)
    if union.shape != (PATCH_SIZE, PATCH_SIZE):
        union = cv2.resize(union, (PATCH_SIZE, PATCH_SIZE), interpolation=cv2.INTER_NEAREST)
    return union


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--vit-path",
        default="./crossvit/best_final.pth",
        help="Default is the verified, paper-matching retrained checkpoint. "
        "nwrdf_15.pth (the original shipped checkpoint) is known-bad -- doesn't reproduce the paper's "
        "numbers AND fails to unpickle under the current transformers version. Don't default to it.",
    )
    parser.add_argument("--yolo-weights", required=True)
    parser.add_argument(
        "--classifier-onnx",
        default=None,
        help="Path to an alternative classifier's ONNX export (e.g. a quantized lightweight "
        "candidate) to use INSTEAD of the default ViT-base classify step. Requires "
        "--classifier-timm-model too, to resolve the correct preprocessing.",
    )
    parser.add_argument(
        "--classifier-timm-model",
        default=None,
        help="timm model name for --classifier-onnx (e.g. efficientvit_b0.r224_in1k).",
    )
    parser.add_argument(
        "--downscale-max-dim",
        type=int,
        default=0,
        help="0 = full/native resolution (matches this project's verified Table 4 protocol). "
        "2000 matches production's resize_image_max_dim default -- resizes BOTH image and mask "
        "identically before patching, LANCZOS (production's only filter).",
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
        "sees full color). Isolates whether YOLO26-seg specifically depends on hue.",
    )
    args = parser.parse_args()
    desat_classifier = args.desaturate or args.desaturate_classifier
    desat_segmenter = args.desaturate or args.desaturate_segmenter
    yolo_weights_path = (ORIGINAL_CWD / args.yolo_weights).resolve()

    alt_classifier = None
    if args.classifier_onnx:
        if not args.classifier_timm_model:
            print("--classifier-onnx requires --classifier-timm-model.")
            sys.exit(1)
        classifier_onnx_path = (ORIGINAL_CWD / args.classifier_onnx).resolve()
        print(f"Loading alternative classifier: {args.classifier_timm_model} <- {classifier_onnx_path}", flush=True)
        session, transform = load_onnx_classifier(str(classifier_onnx_path), args.classifier_timm_model)
        alt_classifier = (session, transform)
    else:
        print(f"Loading ViT classifier (verified call chain): {args.vit_path}", flush=True)
        ok = backend.load_models(
            args.vit_path,
            "./DCFM-master/best_ep12_Smeasure0.7256.pth",  # unused here, passed to match the exact verified call signature
            use_onnx_flag=False,
        )
        if not ok:
            print("Failed to load ViT model.")
            sys.exit(1)

    print(f"Loading YOLO26-seg checkpoint: {yolo_weights_path}", flush=True)
    if not yolo_weights_path.exists():
        print(f"File not found: {yolo_weights_path}")
        sys.exit(1)
    yolo_model = YOLO(str(yolo_weights_path))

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
            image = resize_image_max_dim(image, args.downscale_max_dim)
            mask = mask.resize(image.size, Image.NEAREST)

        coords = create_patches_original(image)
        patches = [image.crop((x, y, x + PATCH_SIZE, y + PATCH_SIZE)) for x, y in coords]
        classify_patches = [desaturate_patch(p) for p in patches] if desat_classifier else patches
        segment_patches = [desaturate_patch(p) for p in patches] if desat_segmenter else patches
        mask_patches = [mask.crop((x, y, x + PATCH_SIZE, y + PATCH_SIZE)) for x, y in coords]

        gt_binaries, gt_rust_flags = [], []
        for mp in mask_patches:
            arr = np.array(mp.convert("L"))
            binary = (arr > GT_BINARIZE_THRESHOLD).astype(np.uint8)
            gt_binaries.append(binary)
            gt_rust_flags.append(int(binary.sum()) > RUST_PIXEL_COUNT_THRESHOLD)

        if alt_classifier:
            session, transform = alt_classifier
            rust_indices, _predictions = classify_patches_onnx(classify_patches, session, transform, CONFIDENCE_THRESHOLD)
        else:
            rust_indices, _predictions = backend.classify_patches_with_vit(classify_patches, CONFIDENCE_THRESHOLD)

        pred_binaries = [np.zeros((PATCH_SIZE, PATCH_SIZE), dtype=np.uint8) for _ in patches]
        for i in rust_indices:
            pred_binaries[i] = run_yolo_on_patch(yolo_model, segment_patches[i])

        img_tp = img_fp = img_fn = img_tn = 0
        for i in range(len(patches)):
            gt_flat = gt_binaries[i].flatten()
            pred_flat = pred_binaries[i].flatten()
            img_tp += int(((gt_flat == 1) & (pred_flat == 1)).sum())
            img_fp += int(((gt_flat == 0) & (pred_flat == 1)).sum())
            img_fn += int(((gt_flat == 1) & (pred_flat == 0)).sum())
            img_tn += int(((gt_flat == 0) & (pred_flat == 0)).sum())

        n_gt_rust = sum(gt_rust_flags)
        print(
            f"{img_path.name}: patches={len(patches)} gt_rust={n_gt_rust} vit_rust={len(rust_indices)} "
            f"| pixel tp={img_tp} fp={img_fp} fn={img_fn} tn={img_tn}",
            flush=True,
        )

        seg_tp += img_tp
        seg_fp += img_fp
        seg_fn += img_fn
        seg_tn += img_tn
        total_patches += len(patches)
        total_gt_rust += n_gt_rust
        total_vit_rust += len(rust_indices)

    p = seg_tp / (seg_tp + seg_fp) if (seg_tp + seg_fp) else 0.0
    r = seg_tp / (seg_tp + seg_fn) if (seg_tp + seg_fn) else 0.0
    f1 = 2 * p * r / (p + r) if (p + r) else 0.0
    iou = seg_tp / (seg_tp + seg_fp + seg_fn) if (seg_tp + seg_fp + seg_fn) else 0.0

    print(f"\nTOTAL: {total_patches} patches, {total_gt_rust} GT-rust, {total_vit_rust} ViT-predicted-rust")
    print("Paper reports: 3508 patches (684 rust + 2824 non-rust)")
    print("\nOVERALL (pixel-level, micro-averaged over whole test set):")
    print(f"  precision={p:.4f} recall={r:.4f} f1={f1:.4f} iou={iou:.4f}")
    print(f"  tp={seg_tp} fp={seg_fp} fn={seg_fn} tn={seg_tn}")
    print("\nFor reference -- Paper's DCFM (Table 4, RDM): F1=0.638, IoU=0.471")
    print(f"This checkpoint reaches {100*f1/0.638:.1f}% of DCFM's F1 and {100*iou/0.471:.1f}% of DCFM's IoU.")


if __name__ == "__main__":
    main()
