"""Test triage.onnx on randomly sampled NWRD images that the model never trained on.

Takes NWRD rows from data/manifest.csv in the test split (or val, or both), samples them,
runs the exported INT8 model with the same preprocessing as evaluation, and prints the result.
Optionally copies the sampled photos to a folder so the app can be run on the exact same files.

Save in triage-model/ and run, for example:
    .venv\\Scripts\\python nwrd_sample.py
    .venv\\Scripts\\python nwrd_sample.py --split both --n 20 --seed 1
    .venv\\Scripts\\python nwrd_sample.py --copy-to C:\\Users\\LENOVO\\Pictures\\nwrd_unseen
"""
import argparse
import csv
import json
import random
import shutil
import sys
from pathlib import Path

import numpy as np
import onnxruntime as ort
from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT))
from triage.data import eval_transform

B = ROOT / "exports" / "vit_tiny_patch16_224.augreg_in21k_ft_in1k"

ap = argparse.ArgumentParser()
ap.add_argument("--split", choices=["test", "val", "both", "all"], default="test",
                help="test = never seen; val = never trained on but used to pick the model")
ap.add_argument("--n", type=int, default=0, help="how many to sample (0 = all available)")
ap.add_argument("--seed", type=int, default=None, help="random seed (omit for a new sample each run)")
ap.add_argument("--copy-to", help="folder to copy the sampled photos into")
args = ap.parse_args()

splits = ({"train", "val", "test"} if args.split == "all"
          else {"test", "val"} if args.split == "both" else {args.split})
rows = [r for r in csv.DictReader(open(ROOT / "data" / "manifest.csv", encoding="utf-8"))
        if r["source"] == "nwrd" and r["split"] in splits]
if not rows:
    raise SystemExit(f"no NWRD rows in split(s) {sorted(splits)}")
rng = random.Random(args.seed)
rng.shuffle(rows)
if args.n:
    rows = rows[:args.n]
print(f"NWRD images in {sorted(splits)}: sampling {len(rows)}"
      + (f" (seed {args.seed})" if args.seed is not None else ""))

pre = json.loads((B / "triage_preprocess.json").read_text(encoding="utf-8"))
lab = {l["index"]: l for l in json.loads((B / "labels.json").read_text(encoding="utf-8"))}
tf = eval_transform(pre["mean"], pre["std"])
sess = ort.InferenceSession(str(B / "triage.onnx"), providers=["CPUExecutionProvider"])
cut = pre["retake_threshold"]
print(f"mean {pre['mean']} | std {pre['std']} | cutoff {cut}\n")

if args.copy_to:
    out = Path(args.copy_to)
    out.mkdir(parents=True, exist_ok=True)

ok = 0
for r in rows:
    src = ROOT / r["path"]
    if not src.is_file():
        print(f"  MISSING  {r['path']}")
        continue
    with Image.open(src) as im:
        x = tf(ImageOps.exif_transpose(im).convert("RGB")).unsqueeze(0).numpy()
    z = sess.run(None, {"pixel_values": x})[0][0]
    p = np.exp(z - z.max())
    p /= p.sum()
    top = np.argsort(-p)[:3]
    i = int(top[0])
    route = "reject (retake)" if p[i] < cut else lab[i]["route"]
    good = route == "rust_pipeline"
    ok += good
    second = f"{lab[int(top[1])]['id']} {p[top[1]]:.2f}"
    print(f"{'OK  ' if good else 'FAIL'}  {p[i]:.2f}  {lab[i]['id']:24} {route:16} "
          f"(2nd: {second})  [{r['split']}] {src.name}")
    if args.copy_to:
        shutil.copy2(src, out / f"{r['split']}__{src.name}")

print(f"\nrouted to rust pipeline: {ok} / {len(rows)} ({ok / len(rows):.0%})")
if args.copy_to:
    print(f"copied to {args.copy_to}  (give this folder to the app for a like-for-like check)")
