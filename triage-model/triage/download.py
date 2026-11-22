"""Fetch the datasets listed in sources.yaml into data/raw/<id>/.

Zenodo, git and Kaggle sources are downloaded automatically. Mendeley and gts.ai have no
stable public download API, so for `fetch: manual` this prints what to download and where
to unzip it. Already-present sources are skipped.

    python -m triage.download            # everything it can
    python -m triage.download --only cotton_punjab plantdoc
"""

from __future__ import annotations

import argparse
import io
import os
import random
import shutil
import subprocess
import sys
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import requests

from .config import ROOT, Source, load_sources

RAW = ROOT / "data" / "raw"


IMAGE_EXT = {".jpg", ".jpeg", ".png", ".bmp", ".webp"}


def _count_images(folder: Path) -> int:
    if not folder.exists():
        return 0
    return sum(1 for _, _, files in os.walk(folder, followlinks=True)
               for f in files if Path(f).suffix.lower() in IMAGE_EXT)


def _has_images(folder: Path) -> bool:
    return _count_images(folder) > 0


def _unzip_all(folder: Path) -> None:
    for z in list(folder.rglob("*.zip")):
        print(f"  unzipping {z.name}")
        with zipfile.ZipFile(z) as zf:
            zf.extractall(z.parent / z.stem)
        z.unlink()


def download_file(url: str, target: Path, size: int, retries: int = 20) -> None:
    """Resumes from where a dropped connection stopped (HTTP Range), up to `retries` times."""
    part = target.with_suffix(target.suffix + ".part")
    for attempt in range(retries):
        have = part.stat().st_size if part.exists() else 0
        if have >= size:
            break
        headers = {"Range": f"bytes={have}-"} if have else {}
        try:
            with requests.get(url, stream=True, timeout=120, headers=headers) as r:
                r.raise_for_status()
                if have and r.status_code != 206:  # server ignored Range: start over
                    have = 0
                with open(part, "ab" if have else "wb") as out:
                    for chunk in r.iter_content(1 << 20):
                        out.write(chunk)
        except (requests.RequestException, ConnectionError) as e:
            done = part.stat().st_size if part.exists() else 0
            print(f"  connection dropped at {done / 1e6:.0f}/{size / 1e6:.0f} MB, resuming ({e.__class__.__name__})")
    if not part.exists() or part.stat().st_size < size:
        raise RuntimeError(f"{target.name}: still incomplete after {retries} attempts; rerun to resume")
    part.rename(target)


def fetch_zenodo(src: Source, dest: Path) -> None:
    record = src.raw["zenodo"]
    meta = requests.get(f"https://zenodo.org/api/records/{record}", timeout=60).json()
    for f in meta.get("files", []):
        print(f"  {f['key']} ({f['size'] / 1e6:.0f} MB)")
        download_file(f["links"]["self"], dest / f["key"], f["size"])
    _unzip_all(dest)


class _RemoteFile(io.RawIOBase):
    """Read-only, seekable view of a URL using HTTP Range requests (enough for zipfile)."""

    def __init__(self, url: str):
        self.url, self.pos = url, 0
        self.size = int(requests.head(url, timeout=60, allow_redirects=True).headers["Content-Length"])

    def seekable(self):
        return True

    def readable(self):
        return True

    def tell(self):
        return self.pos

    def seek(self, offset, whence=io.SEEK_SET):
        self.pos = {io.SEEK_SET: 0, io.SEEK_CUR: self.pos, io.SEEK_END: self.size}[whence] + offset
        return self.pos

    def readinto(self, b):
        if self.pos >= self.size:
            return 0
        end = min(self.pos + len(b), self.size) - 1
        data = requests.get(self.url, headers={"Range": f"bytes={self.pos}-{end}"}, timeout=120).content
        b[: len(data)] = data
        self.pos += len(data)
        return len(data)


def fetch_coco(src: Source, dest: Path) -> None:
    """Random COCO 2017 images as not_a_leaf examples, without downloading the 815 MB zip.

    Reads only the zip's file list (a few hundred KB from the end of the file), samples
    `coco_sample` names with a fixed seed, and downloads those images one by one.
    """
    n = int(src.raw.get("coco_sample", 2000))
    out = dest / "coco"
    out.mkdir(parents=True, exist_ok=True)
    print(f"  reading the COCO file list (no full download)...")
    with zipfile.ZipFile(io.BufferedReader(_RemoteFile(src.raw["coco_zip"]), buffer_size=1 << 20)) as zf:
        names = sorted(n_ for n_ in zf.namelist() if n_.lower().endswith(".jpg"))
    picked = random.Random(0).sample(names, min(n, len(names)))
    todo = [p for p in picked if not (out / Path(p).name).exists()]
    print(f"  {len(picked)} images sampled, {len(picked) - len(todo)} already here, downloading {len(todo)}")

    def get(name: str) -> bool:
        target = out / Path(name).name
        for _ in range(5):
            try:
                r = requests.get(src.raw["coco_images"] + Path(name).name, timeout=120)
                r.raise_for_status()
                target.write_bytes(r.content)
                return True
            except requests.RequestException:
                continue
        return False

    ok = 0
    with ThreadPoolExecutor(max_workers=16) as pool:
        for i, success in enumerate(pool.map(get, todo), 1):
            ok += success
            if i % 100 == 0 or i == len(todo):
                print(f"  {i}/{len(todo)}")
    if ok < len(todo):
        print(f"  {len(todo) - ok} images failed; rerun to retry just those")
    (dest / "SOURCES.txt").write_text(
        "coco/: random sample of COCO 2017 val (https://cocodataset.org). Annotations CC BY 4.0;\n"
        "images keep their Flickr licences (fine for research; check before any public release).\n"
        "phone/: photos taken by the team (no grass, weeds or houseplant close-ups).\n"
    )


def fetch_git(src: Source, dest: Path) -> None:
    subprocess.run(["git", "clone", "--depth", "1", src.raw["git"], str(dest / "repo")], check=True)
    shutil.rmtree(dest / "repo" / ".git", ignore_errors=True)


def fetch_kaggle(src: Source, dest: Path) -> None:
    if shutil.which("kaggle") is None:
        print("  kaggle CLI not found: `pip install kaggle`, put your API token in ~/.kaggle/kaggle.json, rerun.")
        return
    subprocess.run(["kaggle", "datasets", "download", "-d", src.raw["kaggle"], "-p", str(dest)], check=True)
    _unzip_all(dest)


def fetch_hf(src: Source, dest: Path) -> None:
    from huggingface_hub import snapshot_download
    snapshot_download(repo_id=src.raw["hf"], repo_type="dataset", local_dir=str(dest / "repo"))
    _unzip_all(dest)


def fetch_local(src: Source, dest: Path) -> None:
    target = (ROOT / src.raw["local"]).resolve()
    if not target.exists():
        print(f"  {target} not found (run `git lfs pull` in the repo root)")
        return
    link = dest / "images"
    if not link.exists():
        link.symlink_to(target, target_is_directory=True)
    print(f"  linked {target}")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", nargs="*", help="source ids to fetch (default: all)")
    args = ap.parse_args()

    for src in load_sources():
        if args.only and src.id not in args.only:
            continue
        dest = RAW / src.id
        if src.fetch != "coco" and _has_images(dest):  # coco tops up its own sample
            print(f"[skip] {src.id}: already has images")
            continue
        dest.mkdir(parents=True, exist_ok=True)
        print(f"[{src.fetch}] {src.id}: {src.name}")
        try:
            {"zenodo": fetch_zenodo, "git": fetch_git, "kaggle": fetch_kaggle, "local": fetch_local,
             "coco": fetch_coco, "hf": fetch_hf}.get(
                src.fetch, lambda s, d: print("  manual download, see Status below")
            )(src, dest)
        except Exception as e:  # keep going; one dead link shouldn't stop the rest
            print(f"  FAILED: {e}", file=sys.stderr)

    # One status line per source, so it's obvious what is left to do.
    print("\nStatus:")
    todo = 0
    for src in load_sources():
        dest = RAW / src.id
        n = _count_images(dest)
        if n:
            print(f"  [ready]   {src.id:16} {n} images")
        else:
            todo += 1
            how = {"manual": "download by hand, unzip into",
                   "kaggle": "needs the kaggle CLI + API token (see README), or download by hand into"
                   }.get(src.fetch, "rerun download.py (it resumes), or download by hand into")
            print(f"  [missing] {src.id:16} {how} data/raw/{src.id}/\n  {'':26}{src.url}")
    print("\nAll sources ready. Next: python -m triage.build_dataset" if not todo else
          f"\n{todo} source(s) missing. You can still run `python -m triage.build_dataset` with what is ready.")

if __name__ == "__main__":
    main()
