"""Which severity number should the app report? Compares, on the 90 case photos, three readings
of the same pipeline run against the hand-drawn oracle (rust pixels / leaf pixels):

  patch_share  what the app reports today: rust patches / all patches * 100
  mask_photo   the app's stitched rust mask as a share of the whole photo
  mask_leaf    the app's rust mask / leaf pixels (HSV plant-tissue filter, rust counted as leaf),
               the same definition as the oracle and as Cobb-style "% of leaf area"

Writes severity_def.json and prints error, rank correlation and Cobb-band agreement.

    rag-agent/.venv/bin/python -I paper/cases/severity_def.py
"""
import json
import os
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import photos as P  # noqa: E402  (loads eval_leaf_skip as P.lsk)


def ranks(x):
    return np.argsort(np.argsort(x)).astype(float)


def spearman(a, b):
    return float(np.corrcoef(ranks(a), ranks(b))[0, 1])


def band(p):  # the app's Cobb bands (cobb_scale.dart)
    return 0 if p == 0 else 1 if p < 5 else 2 if p < 10 else 3 if p < 20 else 4 if p < 40 else 5


def main():
    meta = json.load(open(os.path.join(HERE, "photos.json")))["photos"]
    models = P.lsk.Models()
    rows = []
    for ph in meta:
        folder, name = ph["nwrd_image"].split("/")
        full = Image.open(os.path.join(P.DATA, folder, "images", name)).convert("RGB")
        crop = full.crop(tuple(ph["box"]))
        pct, n_rust, n, mask, shrunk = P.measure(models, np.asarray(crop))
        leaf = P.leaf_mask(np.asarray(shrunk)) | mask
        rows.append({"photo_id": ph["photo_id"], "split": ph["split"], "oracle": ph["oracle_pct_of_leaf"],
                     "patch_share": round(pct, 2), "mask_photo": round(100 * mask.mean(), 2),
                     "mask_leaf": round(100 * mask.sum() / max(leaf.sum(), 1), 2)})
        print(ph["photo_id"], rows[-1], file=sys.stderr)
    json.dump(rows, open(os.path.join(HERE, "severity_def.json"), "w"), indent=1)
    o = np.array([r["oracle"] for r in rows])
    print(f"{len(rows)} photos; oracle mean {o.mean():.2f}% of leaf\n")
    print("| Reading | mean % | mean abs error vs oracle | rank corr | same Cobb band as oracle |")
    print("|---|---|---|---|---|")
    for k in ("patch_share", "mask_photo", "mask_leaf"):
        x = np.array([r[k] for r in rows])
        same = np.mean([band(a) == band(b) for a, b in zip(x, o)])
        print(f"| {k} | {x.mean():.2f} | {np.abs(x - o).mean():.2f} | {spearman(x, o):.2f} | {same:.2f} |")


if __name__ == "__main__":
    main()
