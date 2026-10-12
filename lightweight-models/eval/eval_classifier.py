"""
Scores a lightweight classifier candidate (MobileNetV4, RepViT, StarNet,
EfficientViT, FastViT) on NWRD/test using the SAME verified Table 3
protocol as segmentation-baseline/eval_true_protocol.py: same patch grid
(create_patches_original, boundary patches discarded), same GT threshold
(>150 pixel count), same scoring (precision/recall/f1/accuracy pooled over
the whole test set).

Unlike the 4 segmentation eval scripts, this does NOT go through
server_onnx.py at all -- Table 3 IS the classification task itself (what
ViT's classify_patches_with_vit does), so these candidates are direct
replacements being scored against ground truth directly, not gated behind
a verified upstream call chain the way the segmentation candidates were
gated behind ViT's classify step.

One shared script (not 5) since all 5 candidates share an identical
inference interface: timm.create_model(..., num_classes=2), preprocessing
resolved from the model's own pretrained config, one logits->argmax call
per patch. Handles both PyTorch (.pth) and ONNX (.onnx) weights.

Usage:
    python eval_classifier.py --timm-model efficientvit_b0.r224_in1k \
        --weights ../classification/checkpoints_efficientvit_b0/best.pth
    python eval_classifier.py --timm-model efficientvit_b0.r224_in1k \
        --weights ../classification/efficientvit_b0_quantized.onnx
"""

import argparse
import sys
from pathlib import Path

import numpy as np
import onnxruntime as ort
import timm
import torch
from PIL import Image
from torchvision import transforms as torchvision_transforms

LIGHTWEIGHT_MODELS_ROOT = Path(__file__).resolve().parents[1]
RESEARCH_ROOT = LIGHTWEIGHT_MODELS_ROOT.parent

sys.path.insert(0, str(LIGHTWEIGHT_MODELS_ROOT / "data"))
from nwrd_patch_dataset import create_patches_original, PATCH_SIZE, GT_BINARIZE_THRESHOLD, RUST_PIXEL_COUNT_THRESHOLD  # noqa: E402

IMAGES_DIR = RESEARCH_ROOT / "data" / "nwrd" / "test" / "images"
MASKS_DIR = RESEARCH_ROOT / "data" / "nwrd" / "test" / "masks"
CONFIDENCE_THRESHOLD = 0.5


def _softmax(logits: np.ndarray) -> np.ndarray:
    e = np.exp(logits - logits.max())
    return e / e.sum()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--timm-model", required=True,
                         help="Needed even for .onnx weights, to resolve the correct input size/normalization "
                              "from the architecture's own pretrained config.")
    parser.add_argument("--weights", required=True)
    parser.add_argument("--device", default="cpu")
    args = parser.parse_args()
    weights_path = Path(args.weights).resolve()
    if not weights_path.exists():
        print(f"File not found: {weights_path}")
        sys.exit(1)

    device = torch.device(args.device)
    is_onnx = weights_path.suffix == ".onnx"

    print(f"Resolving preprocessing for {args.timm_model}...", flush=True)
    ref_model = timm.create_model(args.timm_model, pretrained=False, num_classes=2)
    data_config = timm.data.resolve_data_config({}, model=ref_model)
    del ref_model
    # Matches classification/train.py's build_model_and_transforms() (post
    # resize/crop fix, Aug 2026): direct resize to the model's own target
    # size, own mean/std, no separate crop step. NOT timm's own
    # is_training=False transform -- that resizes UP past the target size
    # then center-crops back down, which is wrong for patches that already
    # come out of nwrd_patch_dataset.py at exactly the model's input size.
    # Scoring a fix-retrained checkpoint with the old crop transform here
    # would silently reintroduce the same train/eval mismatch from the
    # opposite direction.
    target_size = data_config["input_size"][-1]  # square H==W for all 8 candidates
    transform = torchvision_transforms.Compose([
        torchvision_transforms.Resize((target_size, target_size), interpolation=torchvision_transforms.InterpolationMode.BICUBIC),
        torchvision_transforms.ToTensor(),
        torchvision_transforms.Normalize(mean=data_config["mean"], std=data_config["std"]),
    ])

    print(f"Loading {'ONNX' if is_onnx else 'PyTorch'} weights: {weights_path}", flush=True)
    if is_onnx:
        session = ort.InferenceSession(str(weights_path), providers=["CPUExecutionProvider"])
        model = None
    else:
        model = timm.create_model(args.timm_model, pretrained=False, num_classes=2)
        loaded = torch.load(str(weights_path), map_location=device)
        if isinstance(loaded, dict) and "model_state_dict" in loaded:
            # last.pth carries "epoch"/"best_val_loss"; best.pth (post-fix)
            # carries "epoch"/"val_loss" -- checked separately rather than
            # printing a blanket "epoch=None" for a best.pth saved before
            # this fix, which would look identical to one that's genuinely
            # missing the data. If both are None, this checkpoint predates
            # the fix and its filename's epoch number (if any) is unverified.
            epoch = loaded.get("epoch")
            val_loss = loaded.get("val_loss", loaded.get("best_val_loss"))
            if epoch is not None:
                print(f"  (wrapped checkpoint: epoch={epoch}, val_loss={val_loss})")
            else:
                print("  (wrapped checkpoint: no epoch metadata -- predates the best.pth epoch-tracking fix; "
                      "any epoch number in this file's NAME is not verified against the checkpoint itself)")
            model.load_state_dict(loaded["model_state_dict"])
        else:
            model.load_state_dict(loaded)
        model = model.to(device)
        model.eval()
        session = None

    def classify_patch(patch_image: Image.Image) -> bool:
        x = transform(patch_image).unsqueeze(0)
        if is_onnx:
            logits = session.run(None, {"pixel_values": x.numpy()})[0][0]
        else:
            with torch.no_grad():
                logits = model(x.to(device))[0].cpu().numpy()
        probs = _softmax(logits)
        return bool(probs[1] >= CONFIDENCE_THRESHOLD)

    tp = fp = fn = tn = 0
    total_patches = 0
    total_rust = 0

    for img_path in sorted(IMAGES_DIR.glob("*")):
        mask_path = MASKS_DIR / f"{img_path.stem}.PNG"
        if not mask_path.exists():
            mask_path = MASKS_DIR / f"{img_path.stem}.png"

        image = Image.open(img_path).convert("RGB")
        mask = Image.open(mask_path)

        coords = create_patches_original(image)
        patches = [image.crop((x, y, x + PATCH_SIZE, y + PATCH_SIZE)) for x, y in coords]
        mask_patches = [mask.crop((x, y, x + PATCH_SIZE, y + PATCH_SIZE)) for x, y in coords]

        gt_rust = []
        for mp in mask_patches:
            arr = np.array(mp.convert("L"))
            count = int((arr > GT_BINARIZE_THRESHOLD).sum())
            gt_rust.append(count > RUST_PIXEL_COUNT_THRESHOLD)

        pred_rust = [classify_patch(p) for p in patches]

        img_tp = sum(1 for i in range(len(patches)) if pred_rust[i] and gt_rust[i])
        img_fp = sum(1 for i in range(len(patches)) if pred_rust[i] and not gt_rust[i])
        img_fn = sum(1 for i in range(len(patches)) if not pred_rust[i] and gt_rust[i])
        img_tn = sum(1 for i in range(len(patches)) if not pred_rust[i] and not gt_rust[i])

        n_rust = sum(gt_rust)
        print(
            f"{img_path.name}: total={len(patches)} gt_rust={n_rust} pred_rust={sum(pred_rust)} "
            f"tp={img_tp} fp={img_fp} fn={img_fn} tn={img_tn}",
            flush=True,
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
    acc = (tp + tn) / (tp + fp + fn + tn) if (tp + fp + fn + tn) else 0

    print(f"\nTOTAL: {total_patches} patches, {total_rust} rust, {total_patches - total_rust} non-rust")
    print("Paper reports: 3508 patches (684 rust + 2824 non-rust)")
    print(f"\nOVERALL: precision={p:.3f} recall={r:.3f} f1={f1:.3f} accuracy={acc:.3f}")
    print("Paper reports (ViT-base): precision=0.879 recall=0.787 f1=0.830 accuracy=93.73%")
    print("This project's retrained ViT-base (best_final.pth): see Status.md Table 3 section")


if __name__ == "__main__":
    main()
