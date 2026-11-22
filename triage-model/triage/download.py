"""Fetch the datasets listed in sources.yaml into data/raw/<id>/.

Zenodo, git and Kaggle sources are downloaded automatically. Mendeley and gts.ai have no
stable public download API, so for `fetch: manual` this prints what to download and where
to unzip it. Already-present sources are skipped.

    python -m triage.download            # everything it can
    python -m triage.download --only cotton_punjab plantdoc
"""

from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

import requests

from .config import ROOT, Source, load_sources

RAW = ROOT / "data" / "raw"


def _has_images(folder: Path) -> bool:
    return folder.exists() and any(
        p.suffix.lower() in {".jpg", ".jpeg", ".png", ".bmp", ".webp"} for p in folder.rglob("*")
    )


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


def fetch_git(src: Source, dest: Path) -> None:
    subprocess.run(["git", "clone", "--depth", "1", src.raw["git"], str(dest / "repo")], check=True)
    shutil.rmtree(dest / "repo" / ".git", ignore_errors=True)


def fetch_kaggle(src: Source, dest: Path) -> None:
    if shutil.which("kaggle") is None:
        print("  kaggle CLI not found: `pip install kaggle`, put your API token in ~/.kaggle/kaggle.json, rerun.")
        return
    subprocess.run(["kaggle", "datasets", "download", "-d", src.raw["kaggle"], "-p", str(dest)], check=True)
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

    manual = []
    for src in load_sources():
        if args.only and src.id not in args.only:
            continue
        dest = RAW / src.id
        if _has_images(dest):
            print(f"[skip] {src.id}: already has images")
            continue
        dest.mkdir(parents=True, exist_ok=True)
        print(f"[{src.fetch}] {src.id}: {src.name}")
        try:
            {"zenodo": fetch_zenodo, "git": fetch_git, "kaggle": fetch_kaggle, "local": fetch_local}.get(
                src.fetch, lambda s, d: manual.append(s)
            )(src, dest)
        except Exception as e:  # keep going; one dead link shouldn't stop the rest
            print(f"  FAILED: {e}", file=sys.stderr)

    if manual:
        print("\nDownload these by hand, then unzip each into the folder shown:")
        for s in manual:
            print(f"  {s.id:16} {s.url}\n  {'':16} -> {RAW / s.id}/")
        print("\nFor `negatives`, see README.md, 'not_a_leaf images'.")


if __name__ == "__main__":
    main()
