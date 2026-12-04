"""Runs the app's triage model (mobile-app/assets/triage) on every case photo, with the app's
preprocessing (whole photo, bilinear to 224, mean/std from triage_preprocess.json, retake cutoff).
Writes triage.json: per photo the top class, its confidence and the app's action
(rust = goes to the rust pipeline, retake, other = an advice card for another condition).
The case set assumes the rust route; this records how often the app would actually get there.

    rag-agent/.venv/bin/python -I paper/cases/triage_check.py
"""
import json
import os
from collections import Counter

import numpy as np
import onnxruntime as ort
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
T = os.path.join(HERE, "..", "..", "mobile-app", "assets", "triage")
pp = json.load(open(os.path.join(T, "triage_preprocess.json")))
labels = json.load(open(os.path.join(T, "labels.json")))
sess = ort.InferenceSession(os.path.join(T, "triage.onnx"), providers=["CPUExecutionProvider"])
mean, std = np.array(pp["mean"], np.float32), np.array(pp["std"], np.float32)
out = {}
for ph in json.load(open(os.path.join(HERE, "photos.json")))["photos"]:
    im = Image.open(os.path.join(HERE, "photos", ph["split"], ph["photo_id"] + ".jpg")).convert("RGB")
    x = (np.asarray(im.resize((pp["width"], pp["height"]), Image.BILINEAR), np.float32) / 255 - mean) / std
    logit = sess.run([pp["output_name"]], {pp["input_name"]: x.transpose(2, 0, 1)[None]})[0][0]
    p = np.exp(logit - logit.max()); p /= p.sum()
    i = int(p.argmax())
    action = "retake" if p[i] < pp["retake_threshold"] or labels[i]["route"] == "reject" else \
        ("rust" if labels[i]["route"] == "rust_pipeline" else "other")
    out[ph["photo_id"]] = {"top": labels[i]["id"], "confidence": round(float(p[i]), 3), "action": action,
                           "yellow_rust_prob": round(float(p[0]), 3), "crop": ph["crop"]}
json.dump({"model": pp["model"], "cutoff": pp["retake_threshold"], "photos": out},
          open(os.path.join(HERE, "triage.json"), "w"), indent=1)
c = Counter(v["action"] for v in out.values())
full = Counter(v["action"] for v in out.values() if v["crop"] == "full")
print(f"{pp['model']}: {dict(c)} of {len(out)} photos; full frames {dict(full)}")
