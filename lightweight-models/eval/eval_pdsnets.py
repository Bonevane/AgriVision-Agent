"""
Scores a PDSNets (LinkNet+ResNet18) checkpoint on NWRD/test using the SAME
protocol as segmentation-baseline/eval_table4_rdm.py -- see eval_yolo26seg.py
for the detailed rationale (same verified classify step, same pixel-pooled
scoring, DCFM's group step replaced with one-patch-at-a-time inference).

Usage:
    python eval_pdsnets.py --pds-weights ../segmentation/pdsnets/checkpoints/best.pth
"""

import argparse
import os
import sys
from pathlib import Path

import numpy as np
import onnxruntime as ort
import segmentation_models_pytorch as smp
import torch
from PIL import Image
from torchvision import transforms

LIGHTWEIGHT_MODELS_ROOT = Path(__file__).resolve().parents[1]
RESEARCH_ROOT = LIGHTWEIGHT_MODELS_ROOT.parent
WHEAT_AGENT_BACKEND = RESEARCH_ROOT / "segmentation-baseline"
ORIGINAL_CWD = Path.cwd()

sys.path.insert(0, str(LIGHTWEIGHT_MODELS_ROOT / "data"))
from nwrd_patch_dataset import create_patches_original, PATCH_SIZE, GT_BINARIZE_THRESHOLD, RUST_PIXEL_COUNT_THRESHOLD  # noqa: E402

sys.path.insert(0, str(LIGHTWEIGHT_MODELS_ROOT / "eval"))
from classifier_backend import load_onnx_classifier, classify_patches_onnx  # noqa: E402

os.chdir(WHEAT_AGENT_BACKEND)
sys.path.insert(0, str(WHEAT_AGENT_BACKEND))
import server_onnx as backend  # noqa: E402

IMAGES_DIR = RESEARCH_ROOT / "data" / "nwrd" / "test" / "images"
MASKS_DIR = RESEARCH_ROOT / "data" / "nwrd" / "test" / "masks"
CONFIDENCE_THRESHOLD = 0.5
MASK_PRED_THRESHOLD = 0.5

IMAGENET_MEAN = [0.485, 0.456, 0.406]
IMAGENET_STD = [0.229, 0.224, 0.225]
_image_transform = transforms.Compose([transforms.ToTensor(), transforms.Normalize(mean=IMAGENET_MEAN, std=IMAGENET_STD)])

# Verbatim scaling math from segmentation-baseline/server_onnx.py's
# resize_image_max_dim -- the verified mechanism behind Status.md's existing
# 2000px-vs-3000px DCFM/ViT comparison. Production always uses LANCZOS, so
# that's the only filter this supports (no --resize-filter option -- that
# existed in eval_table4_rdm.py for filter-comparison testing, which isn't
# what this run needs).
def resize_image_max_dim(image: Image.Image, max_dim: int) -> Image.Image:
    width, height = image.size
    current_max = max(width, height)
    if current_max <= max_dim:
        return image
    scale = max_dim / current_max
    new_width, new_height = int(width * scale), int(height * scale)
    return image.resize((new_width, new_height), Image.LANCZOS)


def desaturate_patch(patch: Image.Image) -> Image.Image:
    """Strips hue/saturation, keeping only luminance -- replicated back to 3
    channels so model input shape/normalization are unaffected. Used to test
    whether a model's accuracy collapses without color, i.e. whether it's
    effectively just a hue detector."""
    return patch.convert("L").convert("RGB")


def run_pdsnets_on_patch(model, device, patch_image: Image.Image) -> np.ndarray:
    x = _image_transform(patch_image).unsqueeze(0).to(device)
    with torch.no_grad():
        logits = model(x)
        probs = torch.sigmoid(logits)[0, 0].cpu().numpy()
    return (probs > MASK_PRED_THRESHOLD).astype(np.uint8)


def _sigmoid(x):
    return 1.0 / (1.0 + np.exp(-x))


def run_pdsnets_onnx_on_patch(session: ort.InferenceSession, patch_image: Image.Image) -> np.ndarray:
    x = _image_transform(patch_image).unsqueeze(0).numpy()  # same preprocessing as the PyTorch path
    logits = session.run(None, {"pixel_values": x})[0]
    probs = _sigmoid(logits[0, 0])
    return (probs > MASK_PRED_THRESHOLD).astype(np.uint8)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--vit-path", default="./crossvit/best_final.pth")
    parser.add_argument("--pds-weights", required=True)
    parser.add_argument("--device", default="cpu")
    parser.add_argument(
        "--use-onnx",
        action="store_true",
        help="Load the default ViT via ONNX Runtime instead of PyTorch (e.g. to sidestep a "
        "PyTorch checkpoint pickling issue). Ignored if --classifier-onnx is set.",
    )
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
        "sees full color). Isolates whether PDSNets specifically depends on hue.",
    )
    args = parser.parse_args()
    desat_classifier = args.desaturate or args.desaturate_classifier
    desat_segmenter = args.desaturate or args.desaturate_segmenter
    pds_weights_path = (ORIGINAL_CWD / args.pds_weights).resolve()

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
        print(f"Loading ViT classifier (verified call chain, onnx={args.use_onnx}): {args.vit_path}", flush=True)
        # DCFM itself is unused here (PDSNets replaces it) -- loaded only because
        # load_models() requires both paths to succeed; format must match use_onnx_flag.
        dummy_dcfm_path = (
            "./onnx_models/dcfm_model_dynamic.onnx" if args.use_onnx
            else "./DCFM-master/best_ep12_Smeasure0.7256.pth"
        )
        ok = backend.load_models(
            args.vit_path,
            dummy_dcfm_path,
            use_onnx_flag=args.use_onnx,
        )
        if not ok:
            print("Failed to load ViT model.")
            sys.exit(1)

    print(f"Loading PDSNets checkpoint: {pds_weights_path}", flush=True)
    if not pds_weights_path.exists():
        print(f"File not found: {pds_weights_path}")
        sys.exit(1)

    is_onnx = pds_weights_path.suffix == ".onnx"
    device = torch.device(args.device)

    if is_onnx:
        print("  (.onnx detected -- running via ONNX Runtime, not PyTorch)")
        ort_session = ort.InferenceSession(str(pds_weights_path), providers=["CPUExecutionProvider"])
        model = None
    else:
        model = smp.Linknet(encoder_name="resnet18", encoder_weights=None, in_channels=3, classes=1, activation=None)
        loaded = torch.load(str(pds_weights_path), map_location=device)
        if isinstance(loaded, dict) and "model_state_dict" in loaded:
            # last.pth-style wrapped resume checkpoint (also carries optimizer/scheduler state,
            # epoch, best_val_loss -- only the weights matter for eval).
            print(f"  (wrapped resume checkpoint: epoch={loaded.get('epoch')}, "
                  f"best_val_loss={loaded.get('best_val_loss')}, "
                  f"epochs_since_improvement={loaded.get('epochs_since_improvement')})")
            model.load_state_dict(loaded["model_state_dict"])
        else:
            model.load_state_dict(loaded)  # plain state_dict, e.g. best.pth
        model = model.to(device)
        model.eval()
        ort_session = None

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
            pred_binaries[i] = (
                run_pdsnets_onnx_on_patch(ort_session, segment_patches[i])
                if is_onnx
                else run_pdsnets_on_patch(model, device, segment_patches[i])
            )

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
