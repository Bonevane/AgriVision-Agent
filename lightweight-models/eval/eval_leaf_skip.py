"""
Leaf-patch skipping: can the app skip patches with no leaf in them before the
classifier runs, without losing rust?

Mirrors the farmer app's rust pipeline (mobile-app/lib/vision/rust_pipeline.dart)
with the exact mobile models it ships:
  - photo shrunk so the longer side is 2000 px
  - 224 px patches with 32 px overlap (patch_grid.dart's createPatches)
  - ViT-Tiny quantized classifier, rust if softmax >= 0.5
  - PIDNet-S quantized segmenter on rust patches, sigmoid, 28 -> 224 bilinear
  - the app's severity number: rust patches / all patches * 100 -> Cobb band

The leaf filter runs before the classifier: a patch is skipped when less than
`min_plant` of its pixels look like plant tissue (HSV hue yellow-orange to
green, not grey, not dark). Rust is yellow-orange, so it counts as plant.
Skipped patches count as "no rust" and stay in the denominator, so the
severity number only changes if a skipped patch would have been called rust.

Two parts:
  1. Filter only (no models): on all 105 NWRD images, how many patches are
     skipped, and how many ground-truth rust patches (> 150 rust pixels, the
     paper's rule) would be skipped. The filter has no training, so the
     training images are fair to use here.
  2. Full pipeline with and without the filter on NWRD test (10 images, the
     classifier never saw them): severity change, Cobb band changes, pixel F1
     against the masks, time.

Usage (from lightweight-models/):
    .venv/bin/python eval/eval_leaf_skip.py
Writes eval/leaf_skip_results/RESULTS.md and results.json.
"""

import json
import time
from pathlib import Path

import numpy as np
import onnxruntime as ort
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
DATA = ROOT / "data" / "nwrd"
MODELS = ROOT / "mobile-app" / "assets" / "models"
OUT = Path(__file__).resolve().parent / "leaf_skip_results"

MAX_DIM = 2000
PATCH = 224
OVERLAP = 32
CONF = 0.5
MASK_THRESHOLD = 0.5
GT_BINARIZE = 150
GT_RUST_PIXELS = 150
THRESHOLDS = [0.02, 0.05, 0.10, 0.20, 0.30]

# HSV in PIL's 0-255 scale. Hue 10..75 is about 14..106 degrees: orange,
# yellow, yellow-green, green. Saturation >= 0.18 drops grey sky, white and
# shadow; value >= 0.12 drops near-black.
HUE_LO, HUE_HI, SAT_MIN, VAL_MIN = 10, 75, 46, 31


def sources():
    test = [(p, DATA / "test" / "masks" / f"{p.stem}.png") for p in sorted((DATA / "test" / "images").glob("*.jpg"))]
    val = [(p, DATA / "val" / "masks" / f"{p.stem}.png") for p in sorted((DATA / "val" / "images").glob("*.jpg"))]
    tv = DATA / "NWRD_original_from123server" / "train+val_90images"
    train = [(p, tv / "gts" / f"{p.stem}.png") for p in sorted((tv / "images").glob("*.jpg"))]
    return {"test": test, "val": val, "train+val": train}


def load(img_path, mask_path):
    image = Image.open(img_path).convert("RGB")
    mask = Image.open(mask_path).convert("L")
    if mask.size != image.size:
        mask = mask.resize(image.size, Image.NEAREST)
    w, h = image.size
    if max(w, h) > MAX_DIM:
        s = MAX_DIM / max(w, h)
        size = (round(w * s), round(h * s))
        image = image.resize(size, Image.LANCZOS)
        mask = mask.resize(size, Image.NEAREST)
    return np.asarray(image), (np.asarray(mask) > GT_BINARIZE)


def grid(w, h):
    step = PATCH - OVERLAP
    cols = int(np.ceil((w - OVERLAP) / step))
    rows = int(np.ceil((h - OVERLAP) / step))
    out = []
    for r in range(rows):
        for c in range(cols):
            x = max(min(c * step, w - PATCH), 0)
            y = max(min(r * step, h - PATCH), 0)
            out.append((x, y))
    return out


def plant_fraction(patch_rgb):
    hsv = np.asarray(Image.fromarray(patch_rgb).convert("HSV"))
    h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
    plant = (h >= HUE_LO) & (h <= HUE_HI) & (s >= SAT_MIN) & (v >= VAL_MIN)
    return float(plant.mean())


class Models:
    def __init__(self):
        opts = ort.SessionOptions()
        opts.intra_op_num_threads = 4
        self.cls = ort.InferenceSession(str(MODELS / "vit_tiny_quantized_mobile.onnx"), opts, providers=["CPUExecutionProvider"])
        self.seg = ort.InferenceSession(str(MODELS / "pidnet_quantized_mobile.onnx"), opts, providers=["CPUExecutionProvider"])

    def classify(self, patches):
        if not patches:
            return np.zeros(0)
        x = (np.stack(patches).astype(np.float32) / 255.0 - 0.5) / 0.5
        logits = self.cls.run(["logits"], {"pixel_values": x.transpose(0, 3, 1, 2)})[0]
        e = np.exp(logits - logits.max(axis=1, keepdims=True))
        return (e / e.sum(axis=1, keepdims=True))[:, 1]

    def segment(self, patches):
        mean = np.array([0.485, 0.456, 0.406], np.float32)
        std = np.array([0.229, 0.224, 0.225], np.float32)
        x = ((np.stack(patches).astype(np.float32) / 255.0 - mean) / std).transpose(0, 3, 1, 2)
        small = self.seg.run(["mask_logits"], {"pixel_values": x})[0][:, 0]
        probs = 1 / (1 + np.exp(-np.clip(small, -88, 88)))
        return [np.asarray(Image.fromarray(p.astype(np.float32), mode="F").resize((PATCH, PATCH), Image.BILINEAR)) for p in probs]


def cobb_band(pct):
    if pct == 0:
        return 0
    for i, edge in enumerate([5, 10, 20, 40, 60, 80], start=1):
        if pct < edge:
            return i
    return 7


def run_pipeline(models, image, positions, keep):
    """The app's pipeline on the kept patches. Returns severity %, the
    stitched mask and seconds spent in the models."""
    h, w = image.shape[:2]
    kept = [i for i in range(len(positions)) if keep[i]]
    t0 = time.perf_counter()
    rust = []
    for b in range(0, len(kept), 8):
        idx = kept[b:b + 8]
        probs = models.classify([image[positions[i][1]:positions[i][1] + PATCH, positions[i][0]:positions[i][0] + PATCH] for i in idx])
        rust += [i for i, p in zip(idx, probs) if p >= CONF]
    canvas = np.zeros((h, w), np.float32)
    weight = np.zeros((h, w), np.float32)
    for g in range(0, len(rust), 12):
        idx = rust[g:g + 12]
        masks = models.segment([image[positions[i][1]:positions[i][1] + PATCH, positions[i][0]:positions[i][0] + PATCH] for i in idx])
        for i, m in zip(idx, masks):
            x, y = positions[i]
            canvas[y:y + PATCH, x:x + PATCH] += m
            weight[y:y + PATCH, x:x + PATCH] += 1
    seconds = time.perf_counter() - t0
    canvas = np.divide(canvas, weight, out=np.zeros_like(canvas), where=weight > 0)
    return len(rust) / len(positions) * 100, canvas > MASK_THRESHOLD, seconds, len(rust)


def main():
    OUT.mkdir(exist_ok=True)
    srcs = sources()

    # Part 1: filter only, every image.
    filter_rows = []
    filter_seconds = []
    for split, pairs in srcs.items():
        for img_path, mask_path in pairs:
            image, gt = load(img_path, mask_path)
            h, w = image.shape[:2]
            positions = grid(w, h)
            t0 = time.perf_counter()
            fracs = [plant_fraction(image[y:y + PATCH, x:x + PATCH]) for x, y in positions]
            filter_seconds.append((time.perf_counter() - t0) / len(positions))
            gt_rust = [int(gt[y:y + PATCH, x:x + PATCH].sum()) > GT_RUST_PIXELS for x, y in positions]
            filter_rows.append({"split": split, "image": img_path.name, "fractions": fracs, "gt_rust": gt_rust})

    part1 = []
    for t in THRESHOLDS:
        total = skipped = gt_total = gt_skipped = 0
        images_with_skips = 0
        for r in filter_rows:
            skip = [f < t for f in r["fractions"]]
            total += len(skip)
            skipped += sum(skip)
            gt_total += sum(r["gt_rust"])
            gt_skipped += sum(s and g for s, g in zip(skip, r["gt_rust"]))
            images_with_skips += any(skip)
        part1.append({"min_plant": t, "patches": total, "skipped": skipped, "skipped_pct": 100 * skipped / total,
                      "gt_rust_patches": gt_total, "gt_rust_skipped": gt_skipped, "images_with_skips": images_with_skips,
                      "images": len(filter_rows)})

    # Part 2: full pipeline on test.
    models = Models()
    part2 = {}
    per_image = []
    for img_path, mask_path in srcs["test"]:
        image, gt = load(img_path, mask_path)
        h, w = image.shape[:2]
        positions = grid(w, h)
        fracs = [plant_fraction(image[y:y + PATCH, x:x + PATCH]) for x, y in positions]
        base_pct, base_mask, base_s, base_rust = run_pipeline(models, image, positions, [True] * len(positions))
        row = {"image": img_path.name, "patches": len(positions), "base_pct": base_pct, "base_band": cobb_band(base_pct),
               "base_seconds": base_s, "base_rust": base_rust, "runs": {}}
        for t in THRESHOLDS:
            keep = [f >= t for f in fracs]
            pct, mask, s, n_rust = run_pipeline(models, image, positions, keep)
            row["runs"][t] = {"kept": sum(keep), "pct": pct, "band": cobb_band(pct), "seconds": s, "rust": n_rust,
                              "tp": int((mask & gt).sum()), "fp": int((mask & ~gt).sum()), "fn": int((~mask & gt).sum())}
        row["base"] = {"tp": int((base_mask & gt).sum()), "fp": int((base_mask & ~gt).sum()), "fn": int((~base_mask & gt).sum())}
        per_image.append(row)

    def f1(tp, fp, fn):
        return 2 * tp / (2 * tp + fp + fn) if tp else 0.0

    base_tp = sum(r["base"]["tp"] for r in per_image)
    base_fp = sum(r["base"]["fp"] for r in per_image)
    base_fn = sum(r["base"]["fn"] for r in per_image)
    base_time = sum(r["base_seconds"] for r in per_image)
    base_rust_calls = sum(r["base_rust"] for r in per_image)
    for t in THRESHOLDS:
        runs = [r["runs"][t] for r in per_image]
        part2[t] = {
            "kept_pct": 100 * sum(x["kept"] for x in runs) / sum(r["patches"] for r in per_image),
            # Kept patches are classified the same either way, so a skip can only remove a rust call.
            "rust_calls_lost": base_rust_calls - sum(x["rust"] for x in runs),
            "max_severity_change": max(abs(x["pct"] - r["base_pct"]) for x, r in zip(runs, per_image)),
            "band_changes": sum(x["band"] != r["base_band"] for x, r in zip(runs, per_image)),
            "f1": f1(sum(x["tp"] for x in runs), sum(x["fp"] for x in runs), sum(x["fn"] for x in runs)),
            "model_seconds": sum(x["seconds"] for x in runs),
        }

    results = {"filter": part1, "pipeline": {str(k): v for k, v in part2.items()}, "per_image": per_image,
               "baseline": {"f1": f1(base_tp, base_fp, base_fn), "model_seconds": base_time, "rust_calls": base_rust_calls},
               "filter_ms_per_patch": 1000 * float(np.mean(filter_seconds))}
    (OUT / "results.json").write_text(json.dumps(results, indent=1, default=str))
    write_report(results)
    print((OUT / "RESULTS.md").read_text())


def write_report(r):
    b = []
    b.append("# Leaf-patch skipping: results\n")
    b.append("Produced by `eval/eval_leaf_skip.py` (see its docstring for the method). Mirrors the farmer app's "
             "pipeline: 2000 px, 224 px patches with 32 px overlap, ViT-Tiny + PIDNet-S quantized mobile models.\n")
    b.append(f"Filter cost on this Mac: {r['filter_ms_per_patch']:.2f} ms per patch.\n")
    b.append("## 1. Filter only, all 105 NWRD images\n")
    b.append("A ground-truth rust patch has more than 150 rust pixels in the mask (the paper's rule).\n")
    b.append("| Skip if plant pixels below | Patches skipped | Images with any skip | Ground-truth rust patches skipped |")
    b.append("|---|---|---|---|")
    for x in r["filter"]:
        b.append(f"| {x['min_plant']:.0%} | {x['skipped']} / {x['patches']} ({x['skipped_pct']:.1f}%) | "
                 f"{x['images_with_skips']} / {x['images']} | {x['gt_rust_skipped']} / {x['gt_rust_patches']} |")
    b.append("\n## 2. Full pipeline, NWRD test (10 images)\n")
    base = r["baseline"]
    b.append(f"Without the filter: pixel F1 {base['f1']:.3f}, {base['rust_calls']} patches called rust, "
             f"{base['model_seconds']:.1f} s in the models (this Mac, 4 threads).\n")
    b.append("| Skip if plant pixels below | Patches kept | Rust calls lost | Largest severity change | Cobb band changes | Pixel F1 | Model time |")
    b.append("|---|---|---|---|---|---|---|")
    for t, x in r["pipeline"].items():
        b.append(f"| {float(t):.0%} | {x['kept_pct']:.1f}% | {x['rust_calls_lost']} | {x['max_severity_change']:.1f} points | "
                 f"{x['band_changes']} / 10 | {x['f1']:.3f} | {x['model_seconds']:.1f} s |")
    (OUT / "RESULTS.md").write_text("\n".join(b) + "\n")


if __name__ == "__main__":
    main()
