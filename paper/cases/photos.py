"""Leaf photos for the case set: NWRD images the rust classifier never
trained on, plus crops of them so rust amounts span healthy to heavy.

Photos: NWRD val (5 images) for the dev split, NWRD test (10) for the test
split. Each image gives its full frame and crops at 1/2 and 1/3 of its sides
on a grid. A crop is a plausible farmer photo (closer framing of the same
leaves) and has a hand-drawn rust mask, so every photo gets two severities:

  measured   what the app reports: the farmer app's exact pipeline and mobile
             models (eval_leaf_skip.py): photo shrunk to 2000 px, 224 px
             patches with 32 px overlap, ViT-Tiny rust if p >= 0.5, PIDNet-S
             mask on the rust patches, severity = mask pixels / leaf pixels * 100
             (leaf as for the oracle). Until December 2026 the app reported
             rust patches / all patches * 100 instead; that is kept as
             patch_share_pct (severity_def.py compares the two).
  oracle     from the mask: rust pixels / leaf pixels * 100 (leaf = HSV
             plant-tissue filter from eval_leaf_skip.py; rust counts as leaf)

Crops are chosen per image to spread oracle severity over bins, healthy
included. Writes photos/{dev,test}/<id>.jpg (max 1600 px, for the expert
workbook), photos/<id>_overlay.png and photos.json.

Usage (from the repo root):
    rag-agent/.venv/bin/python -I paper/cases/photos.py
"""
import importlib.util
import json
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
spec = importlib.util.spec_from_file_location("lsk", os.path.join(ROOT, "lightweight-models", "eval", "eval_leaf_skip.py"))
lsk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lsk)

DATA = os.path.join(ROOT, "data", "nwrd")
OUT = os.path.join(HERE, "photos")
BINS = [(0, 0), (0, 1), (1, 3), (3, 7), (7, 15), (15, 101)]  # oracle % of leaf; (0, 0) = no rust pixels
PER_IMAGE = 6
SHOW_MAX = 1600


def leaf_mask(rgb):
    hsv = np.asarray(Image.fromarray(rgb).convert("HSV"))
    h, s, v = hsv[..., 0], hsv[..., 1], hsv[..., 2]
    return (h >= lsk.HUE_LO) & (h <= lsk.HUE_HI) & (s >= lsk.SAT_MIN) & (v >= lsk.VAL_MIN)


def candidates(w, h):
    out = [("full", 0, 0, w, h)]
    for frac, n in [(0.5, 3), (1 / 3, 4)]:
        cw, ch = int(w * frac), int(h * frac)
        for i in range(n):
            for j in range(n):
                x = round(i * (w - cw) / (n - 1))
                y = round(j * (h - ch) / (n - 1))
                out.append((f"{'h' if frac == 0.5 else 't'}{i}{j}", x, y, cw, ch))
    return out


def oracle(img, gt):
    """Rust pixels / leaf pixels, at a reduced size for speed."""
    small = img.copy()
    small.thumbnail((800, 800))
    g = np.asarray(gt.resize(small.size, Image.NEAREST)) > lsk.GT_BINARIZE
    leaf = leaf_mask(np.asarray(small)) | g
    return 100 * g.sum() / max(leaf.sum(), 1), float(leaf.mean()), float(g.mean() * 100)


def bin_of(p):
    for i, (lo, hi) in enumerate(BINS):
        if (lo == hi == 0 and p == 0) or (lo < p <= hi) or (lo == 0 < hi and 0 < p <= hi):
            return i
    return len(BINS) - 1


def measure(models, rgb):
    """The app's pipeline on one photo. Returns severity %, rust patches,
    patches, and the overlay mask."""
    img = Image.fromarray(rgb)
    w, h = img.size
    if max(w, h) > lsk.MAX_DIM:
        s = lsk.MAX_DIM / max(w, h)
        img = img.resize((round(w * s), round(h * s)), Image.LANCZOS)
    arr = np.asarray(img)
    pos = lsk.grid(*img.size)
    pct, mask, _, n_rust = lsk.run_pipeline(models, arr, pos, [True] * len(pos))
    return pct, n_rust, len(pos), mask, img


def main():
    os.makedirs(OUT, exist_ok=True)
    rng = np.random.default_rng(7)
    models = lsk.Models()
    photos = []
    for split, folder in [("dev", "val"), ("test", "test")]:
        os.makedirs(os.path.join(OUT, split), exist_ok=True)
        for p in sorted(os.listdir(os.path.join(DATA, folder, "images"))):
            stem = os.path.splitext(p)[0]
            full = Image.open(os.path.join(DATA, folder, "images", p)).convert("RGB")
            gt_full = Image.open(os.path.join(DATA, folder, "masks", stem + ".png")).convert("L")
            if gt_full.size != full.size:
                gt_full = gt_full.resize(full.size, Image.NEAREST)
            cands = []
            for name, x, y, cw, ch in candidates(*full.size):
                box = (x, y, x + cw, y + ch)
                sev, leaf_frac, px = oracle(full.crop(box), gt_full.crop(box))
                if leaf_frac < 0.25:
                    continue  # mostly sky or soil: not a leaf photo
                cands.append({"name": name, "box": box, "oracle": sev, "leaf_frac": leaf_frac, "rust_px_pct": px})
            # One crop per severity bin first (full frame preferred), then fill.
            chosen, used = [], set()
            for b in range(len(BINS)):
                pool = [c for c in cands if bin_of(c["oracle"]) == b and c["name"] not in used]
                if pool:
                    pool.sort(key=lambda c: (c["name"] != "full", rng.random()))
                    chosen.append(pool[0])
                    used.add(pool[0]["name"])
            rest = [c for c in cands if c["name"] not in used]
            rng.shuffle(rest)
            chosen += rest[:max(0, PER_IMAGE - len(chosen))]
            for c in chosen:
                pid = f"nwrd{stem}_{c['name']}"
                crop = full.crop(c["box"])
                patch_pct, n_rust, n, mask, shrunk = measure(models, np.asarray(crop))
                leaf = leaf_mask(np.asarray(shrunk)) | mask
                pct = 100 * mask.sum() / max(leaf.sum(), 1)
                show = crop.copy()
                show.thumbnail((SHOW_MAX, SHOW_MAX))
                show.save(os.path.join(OUT, split, pid + ".jpg"), quality=88)
                ov = np.asarray(shrunk).copy()
                ov[mask] = (0.45 * ov[mask] + 0.55 * np.array([255, 0, 255])).astype(np.uint8)
                o = Image.fromarray(ov)
                o.thumbnail((SHOW_MAX, SHOW_MAX))
                o.save(os.path.join(OUT, split, pid + "_overlay.jpg"), quality=85)
                photos.append({"photo_id": pid, "split": split, "nwrd_image": f"{folder}/{p}", "crop": c["name"],
                               "box": list(c["box"]), "measured_pct": round(float(pct), 2),
                               "patch_share_pct": round(patch_pct, 1), "rust_patches": n_rust,
                               "patches": n, "oracle_pct_of_leaf": round(c["oracle"], 2),
                               "oracle_rust_px_pct_of_photo": round(c["rust_px_pct"], 2),
                               "leaf_fraction": round(c["leaf_frac"], 2)})
                print(split, pid, f"measured {pct:5.1f}%  oracle {c['oracle']:5.2f}% of leaf", file=sys.stderr)
    json.dump({"about": __doc__.strip().split("\n\n")[0], "bins_oracle_pct": BINS, "photos": photos},
              open(os.path.join(HERE, "photos.json"), "w"), indent=1)
    m = np.array([p["measured_pct"] for p in photos])
    o = np.array([p["oracle_pct_of_leaf"] for p in photos])
    print(f"{len(photos)} photos; measured mean {m.mean():.1f}%, oracle mean {o.mean():.2f}%, "
          f"Spearman-ish corr {np.corrcoef(np.argsort(np.argsort(m)), np.argsort(np.argsort(o)))[0, 1]:.2f}")


if __name__ == "__main__":
    main()
