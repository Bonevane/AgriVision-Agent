"""Copy test-split photos (never used in training) into one folder per class.

Save in triage-model/ and run:  .venv\\Scripts\\python export_test_photos.py
Output: C:\\Users\\LENOVO\\Pictures\\triage_test\\<class_id>\\<source>__<file name>
"""
import collections
import csv
import random
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent
OUT = Path(r"C:\Users\LENOVO\Pictures\triage_test")
PER_CLASS = 10           # photos per class for the other 28 classes
ALL_OF = {"wheat__yellow_rust"}   # copy every test photo of these classes

rows = [r for r in csv.DictReader(open(ROOT / "data" / "manifest.csv", encoding="utf-8"))
        if r["split"] == "test"]
by_class = collections.defaultdict(list)
for r in rows:
    by_class[r["class_id"]].append(r)

copied, missing = collections.Counter(), 0
for cls, items in sorted(by_class.items()):
    random.Random(0).shuffle(items)
    pick = items if cls in ALL_OF else items[:PER_CLASS]
    dest = OUT / cls
    dest.mkdir(parents=True, exist_ok=True)
    for r in pick:
        src = ROOT / r["path"]
        if not src.is_file():
            missing += 1
            continue
        shutil.copy2(src, dest / f"{r['source']}__{src.name}")
        copied[cls] += 1

for cls, n in sorted(copied.items()):
    print(f"{cls:30} {n}")
print(f"\ncopied {sum(copied.values())} photos to {OUT} | missing files: {missing}")
