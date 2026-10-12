"""
Rust/non-rust patch classification dataset -- reads the rust/ + non_rust/
folders produced by segmentation-baseline/hpc_training/preprocess.py (the
verified port of dataset_preprocessing.ipynb), same folder layout as
segmentation-baseline/crossvit/NWRD_dataset.py's NWRD class.

Deliberately a fresh implementation rather than importing NWRD_dataset.py
directly: that module hardcodes a torchvision Resize((224,224)) + ToTensor
transform inline in train_vit.py, tuned specifically for ViTImageProcessor's
own do_rescale=False convention. The 5 candidates here are plain timm
classifiers (no HF processor involved), so each needs its OWN model-specific
transform (input size, mean/std, crop) via timm.data.resolve_data_config --
reusing NWRD's folder-scanning logic without its ViT-specific transform.
"""

import os

from PIL import Image
from torch.utils.data import Dataset


class RustPatchClassificationDataset(Dataset):
    def __init__(self, root_dir, transform=None):
        self.transform = transform
        self.images = []
        self.labels = []

        rust_dir = os.path.join(root_dir, "rust")
        non_rust_dir = os.path.join(root_dir, "non_rust")
        for filename in sorted(os.listdir(rust_dir)):
            self.images.append(os.path.join(rust_dir, filename))
            self.labels.append(1)
        for filename in sorted(os.listdir(non_rust_dir)):
            self.images.append(os.path.join(non_rust_dir, filename))
            self.labels.append(0)

    def __len__(self):
        return len(self.images)

    def __getitem__(self, idx):
        image = Image.open(self.images[idx]).convert("RGB")
        label = self.labels[idx]
        if self.transform:
            image = self.transform(image)
        return image, label
