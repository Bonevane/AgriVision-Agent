"""
NWRD patch + ground-truth-mask dataset for training/evaluating standalone
segmentation candidates (PDSNets, PIDNet-LW, YOLO26-seg, ...).

Patch-generation logic ported verbatim from
`../../segmentation-baseline/eval_true_protocol.py`'s `create_patches_original` --
the verified-correct core (reproduces the paper's exact Table 1 counts: 3508
total / 684 rust / 2824 non-rust on NWRD/test). Ported rather than imported
directly so this module has no dependency on server_onnx.py / the ViT-DCFM
inference backend, which this dataset has no use for -- we only need patches
+ their binary GT masks here, not the classify-then-segment pipeline.

Deliberately NOT reused from eval_true_protocol.py as-is: its --use-onnx /
--downscale-max-dim / --resize-filter branches and its docstring (which
still incorrectly claims to run against NWRDF/test -- the actual IMAGES_DIR/
MASKS_DIR point at NWRD/test, which is the confirmed-correct split; the
docstring is just stale). None of that complexity belongs in a plain
patch+mask training dataset.
"""

from pathlib import Path

import numpy as np
from PIL import Image
from torch.utils.data import Dataset

PATCH_SIZE = 224
GT_BINARIZE_THRESHOLD = 150
RUST_PIXEL_COUNT_THRESHOLD = 150

REPO_ROOT = Path(__file__).resolve().parents[2]  # repo root
NWRD_ROOT = REPO_ROOT / "data" / "nwrd"
NWRD_HPC_ROOT = REPO_ROOT / "data" / "nwrd-hpc"


def create_patches_original(image: Image.Image):
    """Verbatim port of eval_true_protocol.py's create_patches_original:
    discards incomplete boundary patches (matches dataset_preprocessing.ipynb's
    `while (y + patch_size < img.shape[0])` loop) instead of clamping/reusing
    the last patch like server.py/server_onnx.py's create_patches does."""
    width, height = image.size
    x = y = 0
    coords = []
    while y + PATCH_SIZE < height:
        if x + PATCH_SIZE > width:
            x = 0
            y += PATCH_SIZE
        if y + PATCH_SIZE <= height and x + PATCH_SIZE <= width:
            coords.append((x, y))
        x += PATCH_SIZE
    return coords


def _mask_path_for(images_dir: Path, masks_dir: Path, img_path: Path) -> Path:
    for ext in (".PNG", ".png"):
        candidate = masks_dir / f"{img_path.stem}{ext}"
        if candidate.exists():
            return candidate
    raise FileNotFoundError(f"No mask found for {img_path.name} in {masks_dir}")


class NWRDPatchSegDataset(Dataset):
    """One item = one 224x224 patch + its binary rust mask (0/1 float tensor).

    split: 'train' | 'val' | 'test'. 'train' and 'val' read from
    data/nwrd-hpc/{train,val} (the already-correctly-split 85/5 raw
    images from the earlier ViT retrain work), NOT from
    NWRD_original_from123server/train+val_90images -- that folder is the
    UNSPLIT 90-image pool and contains all 5 val images too (confirmed by
    direct overlap check), so using it directly for 'train' would leak
    validation images into training. 'test' reads from NWRD/test, which is
    a separate, disjoint, already-verified folder.

    rust_only: if True, only yields patches whose GT is a rust patch (count >
    RUST_PIXEL_COUNT_THRESHOLD) -- useful since segmentation training/eval only
    ever runs on patches the classifier has already flagged as rust; non-rust
    patches never reach the segmenter in the real pipeline.
    """

    def __init__(self, split: str = "train", rust_only: bool = True, transform=None):
        if split in ("train", "val"):
            images_dir = NWRD_HPC_ROOT / split / "images"
            masks_dir = NWRD_HPC_ROOT / split / "masks"
        elif split == "test":
            images_dir = NWRD_ROOT / "test" / "images"
            masks_dir = NWRD_ROOT / "test" / "masks"
        else:
            raise ValueError(f"Unknown split: {split}")

        if not images_dir.exists():
            raise FileNotFoundError(
                f"{images_dir} does not exist -- check NWRD_ROOT ({NWRD_ROOT}) and split ('{split}')."
            )

        self.transform = transform
        self.samples = []  # list of (img_path, mask_path, (x, y))

        for img_path in sorted(images_dir.glob("*")):
            mask_path = _mask_path_for(images_dir, masks_dir, img_path)
            with Image.open(img_path) as im:
                coords = create_patches_original(im)
            for xy in coords:
                self.samples.append((img_path, mask_path, xy))

        if rust_only:
            self.samples = [s for s in self.samples if self._is_rust_patch(*s)]

    def _is_rust_patch(self, img_path, mask_path, xy) -> bool:
        x, y = xy
        with Image.open(mask_path) as mask:
            mp = mask.crop((x, y, x + PATCH_SIZE, y + PATCH_SIZE))
            arr = np.array(mp.convert("L"))
        return int((arr > GT_BINARIZE_THRESHOLD).sum()) > RUST_PIXEL_COUNT_THRESHOLD

    def __len__(self):
        return len(self.samples)

    def __getitem__(self, idx):
        img_path, mask_path, (x, y) = self.samples[idx]
        with Image.open(img_path) as im:
            image = im.convert("RGB").crop((x, y, x + PATCH_SIZE, y + PATCH_SIZE))
        with Image.open(mask_path) as mask:
            mp = mask.crop((x, y, x + PATCH_SIZE, y + PATCH_SIZE)).convert("L")
            binary_mask = (np.array(mp) > GT_BINARIZE_THRESHOLD).astype(np.float32)

        if self.transform is not None:
            image, binary_mask = self.transform(image, binary_mask)

        return image, binary_mask


if __name__ == "__main__":
    # Sanity check: rust-only patch count on test should match the verified
    # 684 rust patches (out of 3508 total) -- confirms this port didn't drift
    # from eval_true_protocol.py's already-verified logic.
    ds = NWRDPatchSegDataset(split="test", rust_only=True)
    print(f"test split, rust_only=True: {len(ds)} patches (expected 684)")
    ds_all = NWRDPatchSegDataset(split="test", rust_only=False)
    print(f"test split, rust_only=False: {len(ds_all)} patches (expected 3508)")
