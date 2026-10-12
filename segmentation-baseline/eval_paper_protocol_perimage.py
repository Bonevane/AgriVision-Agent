"""
Same protocol as eval_paper_protocol.py (original, unmodified: overlap-clamped
create_patches, MASK_PIXEL_THRESHOLD=127, RUST_PATCH_PIXEL_COUNT_THRESHOLD
>=150), but prints per-image precision/recall/F1/IoU (segmentation) and
per-image classifier P/R/F1/Acc as it goes, instead of only a pooled summary
at the end.

Usage: python -u eval_paper_protocol_perimage.py
"""

import json
from pathlib import Path

import numpy as np
from PIL import Image

import server_onnx as backend

REPO_ROOT = Path(__file__).parent
NWRD_TEST_IMAGES = REPO_ROOT.parent / "data" / "nwrd" / "test" / "images"
NWRD_TEST_MASKS = REPO_ROOT.parent / "data" / "nwrd" / "test" / "masks"

VIT_PATH = str(REPO_ROOT / "crossvit" / "nwrdf_15.pth")
DCFM_PATH = str(REPO_ROOT / "DCFM-master" / "best_ep12_Smeasure0.7256.pth")

MASK_PIXEL_THRESHOLD = 127
RUST_PATCH_PIXEL_COUNT_THRESHOLD = 150
MASK_PRED_THRESHOLD = 0.5
CONFIDENCE_THRESHOLD = 0.5


def load_test_pairs():
    pairs = []
    for image_path in sorted(NWRD_TEST_IMAGES.glob("*")):
        mask_path = NWRD_TEST_MASKS / f"{image_path.stem}.png"
        if mask_path.exists():
            pairs.append((image_path, mask_path))
    return pairs


def gt_patch_binary(mask_patch: Image.Image) -> np.ndarray:
    arr = np.array(mask_patch.convert("L"))
    return (arr > MASK_PIXEL_THRESHOLD).astype(np.uint8)


def prf(tp, fp, fn):
    p = tp / (tp + fp) if (tp + fp) else 0.0
    r = tp / (tp + fn) if (tp + fn) else 0.0
    f1 = 2 * p * r / (p + r) if (p + r) else 0.0
    return p, r, f1


def main():
    print("Loading models (PyTorch, original/unfixed do_rescale)...", flush=True)
    ok = backend.load_models(VIT_PATH, DCFM_PATH, use_onnx_flag=False)
    if not ok:
        print("Failed to load models.")
        return

    pairs = load_test_pairs()
    print(f"Loaded {len(pairs)} test image/mask pairs.", flush=True)

    total_seg_tp = total_seg_fp = total_seg_fn = total_seg_tn = 0
    total_cls_tp = total_cls_fp = total_cls_fn = total_cls_tn = 0
    total_patches = 0
    total_gt_rust = 0

    for image_path, mask_path in pairs:
        image = Image.open(image_path).convert("RGB")
        mask_img = Image.open(mask_path)

        patches, patch_info, grid_info = backend.create_patches(image, patch_size=224, overlap=0)
        mask_patches = [mask_img.crop((x, y, x + w, y + h)) for (x, y, w, h) in patch_info]
        gt_binaries = [gt_patch_binary(mp) for mp in mask_patches]
        gt_rust_flags = [b.sum() >= RUST_PATCH_PIXEL_COUNT_THRESHOLD for b in gt_binaries]

        rust_indices, _predictions = backend.classify_patches_with_vit(patches, CONFIDENCE_THRESHOLD)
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

        img_seg_tp = img_seg_fp = img_seg_fn = img_seg_tn = 0
        img_cls_tp = img_cls_fp = img_cls_fn = img_cls_tn = 0

        for i in range(len(patches)):
            gt_flat = gt_binaries[i].flatten()
            pred_flat = pred_binaries[i].flatten()
            img_seg_tp += int(((gt_flat == 1) & (pred_flat == 1)).sum())
            img_seg_fp += int(((gt_flat == 0) & (pred_flat == 1)).sum())
            img_seg_fn += int(((gt_flat == 1) & (pred_flat == 0)).sum())
            img_seg_tn += int(((gt_flat == 0) & (pred_flat == 0)).sum())

            if pred_rust_flags[i] and gt_rust_flags[i]:
                img_cls_tp += 1
            elif pred_rust_flags[i] and not gt_rust_flags[i]:
                img_cls_fp += 1
            elif not pred_rust_flags[i] and not gt_rust_flags[i]:
                img_cls_tn += 1
            else:
                img_cls_fn += 1

        seg_p, seg_r, seg_f1 = prf(img_seg_tp, img_seg_fp, img_seg_fn)
        seg_iou = img_seg_tp / (img_seg_tp + img_seg_fp + img_seg_fn) if (img_seg_tp + img_seg_fp + img_seg_fn) else 0.0
        cls_p, cls_r, cls_f1 = prf(img_cls_tp, img_cls_fp, img_cls_fn)
        cls_acc = (img_cls_tp + img_cls_tn) / len(patches) if patches else 0.0

        print(
            f"{image_path.name}: patches={len(patches)} gt_rust={sum(gt_rust_flags)} vit_rust={len(rust_indices)} "
            f"groups={len(patch_groups)} || "
            f"CLS P={cls_p:.3f} R={cls_r:.3f} F1={cls_f1:.3f} Acc={cls_acc:.3f} || "
            f"SEG P={seg_p:.3f} R={seg_r:.3f} F1={seg_f1:.3f} IoU={seg_iou:.3f}",
            flush=True,
        )

        total_seg_tp += img_seg_tp
        total_seg_fp += img_seg_fp
        total_seg_fn += img_seg_fn
        total_seg_tn += img_seg_tn
        total_cls_tp += img_cls_tp
        total_cls_fp += img_cls_fp
        total_cls_fn += img_cls_fn
        total_cls_tn += img_cls_tn
        total_patches += len(patches)
        total_gt_rust += sum(gt_rust_flags)

    seg_p, seg_r, seg_f1 = prf(total_seg_tp, total_seg_fp, total_seg_fn)
    seg_iou = total_seg_tp / (total_seg_tp + total_seg_fp + total_seg_fn) if (total_seg_tp + total_seg_fp + total_seg_fn) else 0.0
    cls_p, cls_r, cls_f1 = prf(total_cls_tp, total_cls_fp, total_cls_fn)
    cls_acc = (total_cls_tp + total_cls_tn) / total_patches if total_patches else 0.0

    print(f"\nTOTAL: {total_patches} patches, {total_gt_rust} GT-rust", flush=True)
    print(f"POOLED CLASSIFIER: P={cls_p:.4f} R={cls_r:.4f} F1={cls_f1:.4f} Acc={cls_acc:.4f}", flush=True)
    print(f"POOLED SEGMENTATION: P={seg_p:.4f} R={seg_r:.4f} F1={seg_f1:.4f} IoU={seg_iou:.4f}", flush=True)
    print("Paper Table 3 (classifier): P=0.879 R=0.787 F1=0.830 Acc=0.9373", flush=True)
    print("Paper Table 4 (RDM seg): F1=0.638 IoU=0.471", flush=True)


if __name__ == "__main__":
    main()
