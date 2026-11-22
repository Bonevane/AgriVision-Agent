"""Run the whole pipeline on tiny synthetic data in a temp folder. Takes ~1 minute on CPU.

    python tests/smoke_test.py

Checks that build -> train -> evaluate -> export run end to end and that the exported
files match the contract. Says nothing about accuracy.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent.parent

SOURCES = """
sources:
  - {id: fake_wheat, name: fake, url: x, licence: x, fetch: manual, crop: wheat, field: true, split: both,
     map: {weird_folder: wheat__healthy, ignore_me: null}}
  - {id: fake_multi, name: fake, url: x, licence: x, fetch: manual, crop: null, field: false, split: both,
     only_crops: [cotton], map: {}}
  - {id: fake_unseen, name: fake, url: x, licence: x, fetch: manual, crop: wheat, field: true, split: test, map: {}}
"""

# (source, relative folder, colour, count). Colours make classes learnable.
FOLDERS = [
    ("fake_wheat", "train/Yellow_Rust", (220, 200, 40), 40),
    ("fake_wheat", "train/Brown-Rust", (150, 80, 30), 40),
    ("fake_wheat", "weird_folder", (40, 160, 60), 40),
    ("fake_wheat", "ignore_me", (0, 0, 0), 5),
    ("fake_wheat", "mystery", (255, 0, 255), 5),           # unmapped on purpose
    ("fake_multi", "Cotton___healthy", (60, 200, 200), 40),
    ("fake_multi", "Tomato___blight", (255, 0, 0), 5),     # crop we don't cover: skipped
    ("fake_unseen", "stripe rust", (215, 195, 45), 12),
]


def make_images(root: Path) -> None:
    rng = np.random.default_rng(0)
    for source, folder, colour, n in FOLDERS:
        d = root / "data" / "raw" / source / folder
        d.mkdir(parents=True, exist_ok=True)
        for i in range(n):
            arr = np.clip(np.array(colour) + rng.normal(0, 25, (96, 128, 3)), 0, 255).astype(np.uint8)
            Image.fromarray(arr).save(d / f"{i}.jpg", quality=90)
    # an exact duplicate across sources, and an unreadable file
    shutil.copy(root / "data/raw/fake_wheat/train/Yellow_Rust/0.jpg", root / "data/raw/fake_unseen/stripe rust/dup.jpg")
    (root / "data/raw/fake_wheat/train/Yellow_Rust/broken.jpg").write_bytes(b"not an image")


def run(root: Path, *args: str) -> str:
    env = {**os.environ, "TRIAGE_ROOT": str(root), "PYTHONPATH": str(HERE)}
    r = subprocess.run([sys.executable, "-m", *args], cwd=HERE, env=env, capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stdout, r.stderr)
        raise SystemExit(f"FAILED: {' '.join(args)}")
    return r.stdout


def main() -> None:
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        shutil.copy(HERE / "classes.yaml", root / "classes.yaml")
        (root / "sources.yaml").write_text(SOURCES)
        make_images(root)

        out = run(root, "triage.build_dataset", "--workers", "2")
        assert "mystery" in out, "unmapped folder should be reported"
        assert "Tomato" not in out, "uncovered crop should be skipped silently"
        assert "1 across sources" in out, out
        print("build_dataset ok")

        run(root, "triage.train", "--model", "mobilenetv3_small_050", "--no-pretrained",
            "--epochs", "2", "--batch-size", "16", "--workers", "0", "--device", "cpu", "--run", "smoke")
        print("train ok")

        res = run(root, "triage.evaluate", "--run", "smoke", "--device", "cpu", "--workers", "0")
        assert "Unseen sources only" in res
        print("evaluate ok")

        for quant in ("dynamic", "static"):
            run(root, "triage.export", "--run", "smoke", "--quant", quant, "--parity-images", "8")
        run(root, "triage.export", "--dummy", "--parity-images", "4")
        for name in ("smoke", "dummy"):
            out_dir = root / "exports" / name
            for f in ("triage.onnx", "triage_preprocess.json", "labels.json", "advice.json"):
                assert (out_dir / f).exists(), f"{name}: missing {f}"
            labels = json.loads((out_dir / "labels.json").read_text(encoding="utf-8"))
            pre = json.loads((out_dir / "triage_preprocess.json").read_text())
            assert [l["index"] for l in labels] == list(range(len(labels)))
            assert all(l["route"] in {"rust_pipeline", "advice_card", "reject"} for l in labels)
            assert pre["width"] == pre["height"] == 224 and len(pre["mean"]) == 3
        print("export ok (dynamic, static, dummy)")
    print("SMOKE TEST PASSED")


if __name__ == "__main__":
    main()
