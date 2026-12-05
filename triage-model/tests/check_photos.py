"""Run the exported triage.onnx on a folder of photos, the same way training/evaluation preprocess them.

Save this file in triage-model/ and run:  .venv\\Scripts\\python check_photos.py
"""
import collections
import json
import sys
from pathlib import Path

import numpy as np
import onnxruntime as ort
from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parent          # triage-model/
sys.path.insert(0, str(ROOT))
from triage.data import eval_transform           # same preprocessing as evaluation

PHOTOS = Path(r"C:\Users\LENOVO\Pictures\triage_test")
B = ROOT / "exports" / "vit_tiny_patch16_224.augreg_in21k_ft_in1k"

pre = json.loads((B / "triage_preprocess.json").read_text(encoding="utf-8"))
lab = {l["index"]: l for l in json.loads((B / "labels.json").read_text(encoding="utf-8"))}
tf = eval_transform(pre["mean"], pre["std"])
sess = ort.InferenceSession(str(B / "triage.onnx"), providers=["CPUExecutionProvider"])
print("mean", pre["mean"], "| std", pre["std"], "| cutoff", pre["retake_threshold"])
print()

classes, routes, n = collections.Counter(), collections.Counter(), 0
for p in sorted(PHOTOS.rglob("*")):
    if p.suffix.lower() not in {".jpg", ".jpeg", ".png", ".bmp", ".webp"}:
        continue
    with Image.open(p) as im:
        x = tf(ImageOps.exif_transpose(im).convert("RGB")).unsqueeze(0).numpy()
    z = sess.run(None, {"pixel_values": x})[0][0]
    pr = np.exp(z - z.max())
    pr /= pr.sum()
    i = int(pr.argmax())
    conf = float(pr[i])
    route = "reject (retake)" if conf < pre["retake_threshold"] else lab[i]["route"]
    classes[lab[i]["id"]] += 1
    routes[route] += 1
    n += 1
    print(f"{conf:5.2f}  {lab[i]['id']:28} {route:16} {p.name}")

print(f"\n{n} photos")
print("routes: ", dict(routes.most_common()))
print("classes:", dict(classes.most_common()))
