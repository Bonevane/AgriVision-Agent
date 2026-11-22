"""Merge every downloaded source into one labelled manifest: data/manifest.csv.

For each image: map its folder name to a class (classes.yaml / sources.yaml), check it
opens, compute a perceptual hash, drop exact duplicates (same image in two datasets is
common), and assign train / val / test.

Splitting: sources with `split: test` go entirely to test (unseen-source test). Other
sources are split ~80/10/10 by image hash, so duplicate copies always land in the same
split and can't leak from train into test.

    python -m triage.build_dataset
    python -m triage.build_dataset --val-pct 10 --test-pct 10
"""

from __future__ import annotations

import argparse
import csv
import fnmatch
import os
from collections import Counter, defaultdict
from multiprocessing import Pool
from pathlib import Path

from PIL import Image

from .config import ROOT, SKIP, Mapper, load_classes, load_sources, normalise

RAW = ROOT / "data" / "raw"
OUT = ROOT / "data" / "manifest.csv"
IMAGE_EXT = {".jpg", ".jpeg", ".png", ".bmp", ".webp"}
GENERIC_DIRS = {"train", "test", "val", "valid", "validation", "images", "image", "img", "data", "dataset"}
MIN_SIDE = 64


def dhash(img: Image.Image) -> str:
    """64-bit difference hash: robust to resizing and re-encoding."""
    g = img.convert("L").resize((9, 8), Image.BILINEAR)
    px = list(g.getdata())
    bits = 0
    for row in range(8):
        for col in range(8):
            bits = (bits << 1) | (px[row * 9 + col] > px[row * 9 + col + 1])
    return f"{bits:016x}"


def inspect(path: str):
    try:
        with Image.open(path) as im:
            im.load()
            w, h = im.size
            if min(w, h) < MIN_SIDE:
                return path, None, w, h, "too small"
            return path, dhash(im), w, h, None
    except Exception as e:  # corrupt or not an image
        return path, None, 0, 0, f"unreadable: {e.__class__.__name__}"


def label_for(path: Path, root: Path) -> str:
    """Nearest folder name that isn't a generic one like train/ or images/."""
    for parent in path.parents:
        if parent == root:
            break
        if normalise(parent.name) not in GENERIC_DIRS:
            return parent.name
    return ""


def walk_images(root: Path, glob: str | None):
    for dirpath, _, files in os.walk(root, followlinks=True):
        for f in files:
            p = Path(dirpath) / f
            if p.suffix.lower() not in IMAGE_EXT:
                continue
            if glob and not fnmatch.fnmatch(str(p.relative_to(root)), glob):
                continue
            yield p


def split_of(source_split: str, h: str, val_pct: int, test_pct: int) -> str:
    if source_split in ("train", "test"):
        return source_split
    bucket = int(h, 16) % 100
    if bucket < test_pct:
        return "test"
    if bucket < test_pct + val_pct:
        return "val"
    return "train"


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--val-pct", type=int, default=10)
    ap.add_argument("--test-pct", type=int, default=10)
    ap.add_argument("--workers", type=int, default=max(1, (os.cpu_count() or 2) - 1))
    args = ap.parse_args()

    classes, crop_patterns = load_classes()
    mapper = Mapper(classes, crop_patterns)
    sources = load_sources()

    candidates = []  # (path, source, label, class_id)
    unmapped: dict[str, Counter] = defaultdict(Counter)
    missing = []
    for src in sources:
        root = RAW / src.id
        if not root.exists():
            missing.append(src.id)
            continue
        for p in walk_images(root, src.raw.get("image_glob")):
            label = label_for(p, root)
            cls = mapper.map(src, label, str(p.relative_to(root)))
            if cls == SKIP:
                continue
            if cls is None:
                unmapped[src.id][label] += 1
                continue
            candidates.append((str(p), src, label, cls))

    print(f"checking {len(candidates)} images with {args.workers} workers...")
    with Pool(args.workers) as pool:
        checked = {r[0]: r for r in pool.imap_unordered(inspect, [c[0] for c in candidates], chunksize=64)}

    rows, seen, bad = [], {}, Counter()
    dup_within, dup_across = 0, 0
    for path, src, label, cls in candidates:
        _, h, w, hgt, err = checked[path]
        if err:
            bad[err.split(":")[0]] += 1
            continue
        if h in seen:
            if seen[h] == src.id:
                dup_within += 1
            else:
                dup_across += 1
            continue
        seen[h] = src.id
        rows.append({
            "path": os.path.relpath(path, ROOT), "source": src.id, "source_label": label,
            "class_id": cls, "crop": mapper.by_id[cls].crop, "field": int(src.field),
            "split": split_of(src.split, h, args.val_pct, args.test_pct),
            "dhash": h, "width": w, "height": hgt,
        })

    OUT.parent.mkdir(parents=True, exist_ok=True)
    with open(OUT, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0].keys()) if rows else ["path"])
        writer.writeheader()
        writer.writerows(rows)

    # ---- report ----
    print(f"\nwrote {len(rows)} images to {OUT.relative_to(ROOT)}")
    print(f"dropped: {dup_within} duplicates within a source, {dup_across} across sources, "
          f"{sum(bad.values())} bad ({dict(bad)})")
    if missing:
        print(f"not downloaded yet: {', '.join(missing)}")

    counts = Counter((r["class_id"], r["split"]) for r in rows)
    present = sorted({r["class_id"] for r in rows})
    print(f"\n{'class':32} {'train':>7} {'val':>6} {'test':>6}")
    for c in present:
        print(f"{c:32} {counts[(c, 'train')]:7} {counts[(c, 'val')]:6} {counts[(c, 'test')]:6}")
    empty = [c.id for c in classes if c.id not in present]
    if empty:
        print(f"\nno images yet (dropped from training): {', '.join(empty)}")

    report = ROOT / "data" / "unmapped.txt"
    with open(report, "w", encoding="utf-8") as f:
        for sid, labels in unmapped.items():
            for label, n in labels.most_common():
                f.write(f"{sid}\t{label}\t{n}\n")
    if unmapped:
        print(f"\nUNMAPPED folders ({sum(sum(c.values()) for c in unmapped.values())} images) -> "
              f"{report.relative_to(ROOT)}. Add them to `map:` in sources.yaml (or map to null to skip):")
        for sid, labels in unmapped.items():
            for label, n in labels.most_common(10):
                print(f"  {sid:16} {label!r:40} {n}")


if __name__ == "__main__":
    main()
