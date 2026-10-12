"""
Augmentation recipe ported verbatim from
segmentation-baseline/hpc_training/preprocess.py (itself a faithful, verified
port of dataset_preprocessing.ipynb -- the original authors' own notebook).
Reused rather than reimplemented so results match exactly: 6 transforms --
horizontal flip, vertical flip, horizontal shear (45deg), vertical shear
(45deg), gamma-darken (gamma=2, applied to the horizontally-flipped copy
specifically), and 45-degree rotation.

Important, easy-to-miss detail preserved from the original: the SAME
augment_one() function is applied independently to the image AND to the raw
(pre-threshold) mask -- including the gamma-darken step on the mask itself.
That looks odd (why gamma-adjust a mask?) but it's intentional: gamma shifts
grayscale values, which can push some rust pixels below the 150 threshold.
That's exactly why a post-augmentation recount exists (see
recheck_and_filter below) -- it's not a bug to route around.
"""

import numpy as np
import cv2
from PIL import Image
import torchvision.transforms as T
import torchvision.transforms.functional as TF

from nwrd_patch_dataset import GT_BINARIZE_THRESHOLD, RUST_PIXEL_COUNT_THRESHOLD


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


def augment_one(img: Image.Image) -> dict:
    """Verbatim port of preprocess.py's augment_one. Called identically on
    an image or a mask -- see module docstring for why the mask also gets
    gamma-darkened."""
    hflip = flip_hor(img)
    return {
        "darkened": dark(hflip, 2),  # gamma applied to the h-flipped copy, matching the notebook exactly
        "hflip": hflip,
        "vflip": flip_ver(img),
        "hshear": shear_horizontal(img),
        "vshear": shear_vertical(img),
        "rotated": rotate_image(img, angle=45),
    }


def augment_pair(image: Image.Image, raw_mask: Image.Image) -> dict:
    """image: RGB patch. raw_mask: single-channel ('L') RAW grayscale mask
    (NOT yet thresholded) -- thresholding happens after augmentation, in
    recheck_and_filter, matching preprocess.py's resplit_after_augmentation.
    Returns {name: (aug_image, aug_raw_mask)} for the 6 named transforms.
    flip/shear/rotate are deterministic (p=1.0), so calling augment_one
    separately on image and mask still keeps them geometrically aligned."""
    img_augs = augment_one(image)
    mask_augs = augment_one(raw_mask)
    return {name: (img_augs[name], mask_augs[name]) for name in img_augs}


def recheck_rust(raw_mask: Image.Image) -> tuple[bool, np.ndarray]:
    """Thresholds a raw grayscale mask and re-checks the rust-pixel-count
    threshold, exactly like preprocess.py's resplit_after_augmentation.
    Returns (still_rust: bool, binary_mask: uint8 array of 0/1)."""
    arr = np.array(raw_mask.convert("L"))
    binary = (arr > GT_BINARIZE_THRESHOLD).astype(np.uint8)
    still_rust = int(binary.sum()) > RUST_PIXEL_COUNT_THRESHOLD
    return still_rust, binary
