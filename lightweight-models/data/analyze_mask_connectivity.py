"""
Checks whether NWRD's ground-truth rust masks are typically one connected
blob per patch, or multiple disconnected lesion regions -- determines whether
YOLO26-seg's per-instance mask format is a natural fit (multi-blob) or needs
collapsing into a single foreground class (mostly single-blob).

Uses NWRDPatchSegDataset(split='test', rust_only=True) -- the 684 rust
patches whose count is already verified against the paper's Table 1.
"""

import sys
from pathlib import Path

import cv2
import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
from nwrd_patch_dataset import NWRDPatchSegDataset

MIN_BLOB_AREA = 10  # pixels; below this, treat as noise/negligible fragment rather than a real separate lesion


def main():
    ds = NWRDPatchSegDataset(split="test", rust_only=True)
    print(f"Analyzing {len(ds)} rust patches (expected 684)...\n")

    blob_counts = []
    blob_counts_filtered = []  # excluding tiny noise blobs < MIN_BLOB_AREA
    all_blob_areas = []
    single_blob_patches = 0
    multi_blob_patches = 0

    for i in range(len(ds)):
        _image, mask = ds[i]
        mask_u8 = (mask > 0).astype(np.uint8)

        num_labels, labels, stats, _centroids = cv2.connectedComponentsWithStats(mask_u8, connectivity=8)
        # label 0 is background, so real blobs are 1..num_labels-1
        areas = stats[1:, cv2.CC_STAT_AREA]
        n_blobs_raw = len(areas)
        n_blobs_filtered = int((areas >= MIN_BLOB_AREA).sum())

        blob_counts.append(n_blobs_raw)
        blob_counts_filtered.append(n_blobs_filtered)
        all_blob_areas.extend(areas.tolist())

        if n_blobs_filtered <= 1:
            single_blob_patches += 1
        else:
            multi_blob_patches += 1

    blob_counts = np.array(blob_counts)
    blob_counts_filtered = np.array(blob_counts_filtered)
    all_blob_areas = np.array(all_blob_areas)

    print("=== Raw connected-component counts (any size, including tiny noise) ===")
    print(f"  mean blobs/patch: {blob_counts.mean():.2f}, median: {np.median(blob_counts):.0f}, "
          f"max: {blob_counts.max()}")
    print(f"  distribution: 1 blob={np.sum(blob_counts==1)}, 2 blobs={np.sum(blob_counts==2)}, "
          f"3-5 blobs={np.sum((blob_counts>=3)&(blob_counts<=5))}, "
          f">5 blobs={np.sum(blob_counts>5)}, 0 blobs (shouldn't happen)={np.sum(blob_counts==0)}")

    print(f"\n=== Filtered (blobs >= {MIN_BLOB_AREA}px only, i.e. ignoring negligible noise fragments) ===")
    print(f"  mean blobs/patch: {blob_counts_filtered.mean():.2f}, median: {np.median(blob_counts_filtered):.0f}, "
          f"max: {blob_counts_filtered.max()}")
    print(f"  single-blob patches: {single_blob_patches} ({100*single_blob_patches/len(ds):.1f}%)")
    print(f"  multi-blob patches:  {multi_blob_patches} ({100*multi_blob_patches/len(ds):.1f}%)")

    print(f"\n=== Blob area stats (all raw blobs, pixels) ===")
    print(f"  min={all_blob_areas.min()}, median={np.median(all_blob_areas):.0f}, "
          f"mean={all_blob_areas.mean():.1f}, max={all_blob_areas.max()}")
    print(f"  blobs < {MIN_BLOB_AREA}px (likely noise): {(all_blob_areas < MIN_BLOB_AREA).sum()} "
          f"of {len(all_blob_areas)} total ({100*(all_blob_areas < MIN_BLOB_AREA).sum()/len(all_blob_areas):.1f}%)")


if __name__ == "__main__":
    main()
