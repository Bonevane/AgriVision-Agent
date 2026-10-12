"""
Parameterized port of dataset_preprocessing.ipynb (segmentation-baseline root),
the original authors' own patch-generation / rust-split / augmentation
pipeline, adapted to run non-interactively as a SLURM batch job instead of a
notebook with manually-run cells.

Faithfully reproduces (verified against the notebook cell-by-cell earlier in
this project):
  - Patch generation: 224x224, discards incomplete boundary patches (no
    clamping/reuse of the last patch).
  - Rust/non-rust split: grayscale mask > 150 counted, patch is "rust" if
    that count is > 150 (strict), else "non-rust".
  - Augmentation (train split only): 6 transforms -- horizontal flip,
    vertical flip, horizontal shear (45 deg), vertical shear (45 deg),
    gamma-darken (gamma=2, applied to the horizontally-flipped image, not
    the original -- matches the notebook exactly), 45-degree rotation.
  - Post-augmentation re-split: re-checks each augmented rust patch against
    the same threshold and reclassifies any that lost their rust pixels
    during the transform into non_rust.
  - Classification folder assembly (rust/ + non_rust/, rebalanced by
    trimming the larger class to match the smaller).
  - Co-saliency folder assembly (groups of up to 12 patches per image).

Difference from the notebook: augmentation only runs when --augment is
passed, instead of relying on a human remembering not to run the training-
only cells against the val/test split (the notebook's own markdown warns
about this but doesn't enforce it in code).

Usage:
  python preprocess.py --source /path/to/NWRD_raw/train --dest /path/to/NWRDProcessed/train --augment
  python preprocess.py --source /path/to/NWRD_raw/val --dest /path/to/NWRDProcessed/val
"""

import argparse
import glob
import os
import shutil

import cv2
import numpy as np
import torchvision.transforms as T
import torchvision.transforms.functional as TF
from PIL import Image

PATCH_SIZE = 224
RUST_THRESHOLD = 150
MAX_GROUP_SIZE = 12


def create_patch_coords(fname):
    x = y = 0
    coords = []
    img = cv2.imread(fname)
    while y + PATCH_SIZE < img.shape[0]:
        if x + PATCH_SIZE > img.shape[1]:
            x = 0
            y += PATCH_SIZE
        if y + PATCH_SIZE <= img.shape[0] and x + PATCH_SIZE <= img.shape[1]:
            coords.append([x, y])
        x += PATCH_SIZE
    return coords


def make_patches(images_paths, masks_paths, images_dir, masks_dir):
    for u in images_paths:
        coords = create_patch_coords(u)
        bgr = cv2.imread(u)
        name = os.path.splitext(os.path.basename(u))[0]
        for count, (px, py) in enumerate(coords):
            cv2.imwrite(os.path.join(images_dir, f"{name}_{count}.png"),
                        bgr[py:py + PATCH_SIZE, px:px + PATCH_SIZE])
    for u in masks_paths:
        coords = create_patch_coords(u)
        bgr = cv2.imread(u)
        name = os.path.splitext(os.path.basename(u))[0]
        for count, (px, py) in enumerate(coords):
            cv2.imwrite(os.path.join(masks_dir, f"{name}_{count}.png"),
                        bgr[py:py + PATCH_SIZE, px:px + PATCH_SIZE])


def split_rust_nonrust(patches_root, destination):
    for sub in ("non_rust/images", "non_rust/masks", "rust/images", "rust/masks"):
        os.makedirs(os.path.join(destination, sub), exist_ok=True)

    masks_paths = glob.glob(os.path.join(patches_root, "masks", "*.png"))
    rust_count = non_rust_count = 0
    for mask_path in masks_paths:
        patch_name = os.path.splitext(os.path.basename(mask_path))[0]
        patch_mask = cv2.imread(mask_path, 0)
        patch_img = cv2.imread(os.path.join(patches_root, "images", patch_name + ".png"))
        count = int(np.sum(patch_mask > RUST_THRESHOLD))
        bucket = "non_rust" if count <= RUST_THRESHOLD else "rust"
        cv2.imwrite(os.path.join(destination, bucket, "images", f"{patch_name}.png"), patch_img)
        cv2.imwrite(os.path.join(destination, bucket, "masks", f"{patch_name}.png"), patch_mask)
        if bucket == "rust":
            rust_count += 1
        else:
            non_rust_count += 1
    print(f"rust={rust_count} non_rust={non_rust_count}")


# --- augmentation, ported verbatim from the notebook ---

def flip_hor(img):
    return T.RandomHorizontalFlip(p=1.0)(img)


def flip_ver(img):
    return T.RandomVerticalFlip(p=1.0)(img)


def shear_vertical(img, shear_factor=45):
    return TF.affine(img, angle=0, translate=(0, 0), scale=1, shear=(0, shear_factor))


def shear_horizontal(img, shear_factor=45):
    return TF.affine(img, angle=0, translate=(0, 0), scale=1, shear=(shear_factor, 0))


def rotate_image(img, angle=45):
    arr = np.array(img)
    h, w = arr.shape[:2]
    m = cv2.getRotationMatrix2D((w / 2, h / 2), angle, 1)
    return Image.fromarray(cv2.warpAffine(arr, m, (w, h)))


def dark(img, gamma):
    return TF.adjust_gamma(img, gamma)


def augment_one(img_path):
    orig = Image.open(img_path)
    hflip = flip_hor(orig)
    vflip = flip_ver(orig)
    hshear = shear_horizontal(orig)
    vshear = shear_vertical(orig)
    darkened = dark(hflip, 2)  # notebook applies gamma to the h-flipped image, not the original
    rotated = rotate_image(orig, angle=45)
    return [darkened, hflip, vflip, hshear, vshear, rotated]


def augment_folder(master_dir):
    for image_name in list(os.listdir(master_dir)):
        image_path = os.path.join(master_dir, image_name)
        for i, aug_img in enumerate(augment_one(image_path)):
            if aug_img.mode == "RGBA":
                aug_img = aug_img.convert("RGB")
            aug_img.save(os.path.join(master_dir, f"aug{i}_{image_name}"), format="png")


def resplit_after_augmentation(rust_dir, non_rust_images_dir, non_rust_masks_dir):
    masks_paths = glob.glob(os.path.join(rust_dir, "masks", "*.png"))
    rust_count = non_rust_count = 0
    for mask_path in masks_paths:
        patch_name = os.path.splitext(os.path.basename(mask_path))[0]
        patch_mask = cv2.imread(mask_path, 0)
        patch_img = cv2.imread(os.path.join(rust_dir, "images", patch_name + ".png"))
        count = int(np.sum(patch_mask > RUST_THRESHOLD))
        if count <= RUST_THRESHOLD:
            os.remove(mask_path)
            os.remove(os.path.join(rust_dir, "images", patch_name + ".png"))
            cv2.imwrite(os.path.join(non_rust_images_dir, f"{patch_name}.png"), patch_img)
            cv2.imwrite(os.path.join(non_rust_masks_dir, f"{patch_name}.png"), patch_mask)
            non_rust_count += 1
        else:
            rust_count += 1
    print(f"post-augmentation: rust={rust_count} reclassified-to-non_rust={non_rust_count}")


def delete_extra_images(directory, target_count):
    files = (glob.glob(os.path.join(directory, "*.JPG"))
             + glob.glob(os.path.join(directory, "*.jpeg"))
             + glob.glob(os.path.join(directory, "*.png")))
    if len(files) > target_count:
        files.sort(key=os.path.getmtime)
        for f in files[:len(files) - target_count]:
            os.remove(f)
        print(f"{len(files) - target_count} images deleted from {directory}")
    elif len(files) < target_count:
        print(f"WARNING: {directory} has fewer than {target_count} images")


def build_classification_folder(destination, dest):
    rust_dir = os.path.join(destination, "rust", "images")
    non_rust_dir = os.path.join(destination, "non_rust", "images")
    rust_out = os.path.join(dest, "calssification", "rust")
    non_rust_out = os.path.join(dest, "calssification", "non_rust")
    os.makedirs(rust_out, exist_ok=True)
    os.makedirs(non_rust_out, exist_ok=True)
    shutil.copytree(rust_dir, rust_out, dirs_exist_ok=True)
    shutil.copytree(non_rust_dir, non_rust_out, dirs_exist_ok=True)
    return rust_out, non_rust_out


def rebalance_classification_folder(rust_out, non_rust_out):
    n_rust, n_non_rust = len(os.listdir(rust_out)), len(os.listdir(non_rust_out))
    if n_rust < n_non_rust:
        delete_extra_images(non_rust_out, n_rust)
    else:
        delete_extra_images(rust_out, n_non_rust)


def split_into_groups(source_dir, images_per_group=MAX_GROUP_SIZE):
    for filename in list(os.listdir(source_dir)):
        if not filename.endswith(".png"):
            continue
        image_no = filename.split("_")[0]
        if not image_no.isdigit():
            image_no = filename.split("_")[1]
        subdir = os.path.join(source_dir, image_no)
        os.makedirs(subdir, exist_ok=True)
        shutil.move(os.path.join(source_dir, filename), subdir)

    for subdir_name in [d for d in os.listdir(source_dir) if os.path.isdir(os.path.join(source_dir, d))]:
        subdir_path = os.path.join(source_dir, subdir_name)
        images = sorted(f for f in os.listdir(subdir_path) if f.lower().endswith((".jpg", ".jpeg", ".png")))
        n_extra_groups = len(images) // images_per_group
        n = 0
        for i in range(max(0, n_extra_groups - 1)):
            new_subdir = os.path.join(source_dir, f"{subdir_name}_part{i + 1}")
            os.makedirs(new_subdir, exist_ok=True)
            for _ in range(images_per_group):
                shutil.move(os.path.join(subdir_path, images[n]), new_subdir)
                n += 1


def build_cosaliency_folder(destination, dest):
    rust_dir = os.path.join(destination, "rust")
    cosaliency_dir = os.path.join(dest, "cosaliency")
    shutil.copytree(rust_dir, cosaliency_dir, dirs_exist_ok=True)
    split_into_groups(os.path.join(cosaliency_dir, "images"))
    split_into_groups(os.path.join(cosaliency_dir, "masks"))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--source", required=True, help="Folder with images/ and masks/ subfolders")
    ap.add_argument("--dest", required=True, help="Output folder for this split (train or val)")
    ap.add_argument("--augment", action="store_true", help="Run augmentation + rebalancing (train split only)")
    args = ap.parse_args()

    patches_path = os.path.join(args.dest, "patches")
    images_dir = os.path.join(patches_path, "images")
    masks_dir = os.path.join(patches_path, "masks")
    os.makedirs(images_dir, exist_ok=True)
    os.makedirs(masks_dir, exist_ok=True)

    images_paths = sorted(glob.glob(os.path.join(args.source, "images", "*")))
    masks_paths = sorted(glob.glob(os.path.join(args.source, "masks", "*")))
    print(f"Found {len(images_paths)} source images, {len(masks_paths)} masks")

    print("Step 1: generating patches...")
    make_patches(images_paths, masks_paths, images_dir, masks_dir)

    print("Step 2: splitting rust / non-rust...")
    destination = os.path.join(args.dest, "RustNonRustSplit")
    split_rust_nonrust(patches_path, destination)

    if args.augment:
        print("Step 3: augmenting rust patches (train split only)...")
        augment_folder(os.path.join(destination, "rust", "images"))
        augment_folder(os.path.join(destination, "rust", "masks"))

        print("Step 4: re-checking augmented patches for lost rust pixels...")
        resplit_after_augmentation(
            os.path.join(destination, "rust"),
            os.path.join(destination, "non_rust", "images"),
            os.path.join(destination, "non_rust", "masks"),
        )

    print("Step 5: building classification/ folder...")
    rust_out, non_rust_out = build_classification_folder(destination, args.dest)

    if args.augment:
        print("Step 6: rebalancing classification/ folder (train split only)...")
        rebalance_classification_folder(rust_out, non_rust_out)

    print("Step 7: building cosaliency/ folder (for DCFM, not needed for ViT-only retrain)...")
    build_cosaliency_folder(destination, args.dest)

    print("Done.")


if __name__ == "__main__":
    main()
