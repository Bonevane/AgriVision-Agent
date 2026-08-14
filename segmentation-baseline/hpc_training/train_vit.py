"""
Parameterized, non-interactive port of crossvit/train_wandb.ipynb, adapted
to run as a SLURM batch job.

Matches the paper's Table 2 hyperparameters exactly (already verified
against the notebook and the paper this session): SGD, lr=3e-8,
weight_decay=0.001, batch_size=8, 50 epochs, binary cross-entropy
(CrossEntropyLoss over 2 classes).

Differences from the notebook:
  - No hardcoded WandB API key. Set WANDB_API_KEY in the environment before
    submitting the job, or leave it unset and this script runs with
    WANDB_MODE=offline (logs locally, sync later with `wandb sync`).
  - Paths are CLI args, not hardcoded to a specific machine.
  - Saves only the best-val-loss checkpoint plus the final epoch, not every
    single epoch (the notebook wrote all 50 to disk).
  - --resume-from / --start-epoch let a killed run continue instead of
    restarting from the pretrained init. Only model weights are restored
    (this script, like the original notebook, never saved optimizer state),
    so this is an approximate resume, not a byte-identical continuation --
    fine for surviving a Colab disconnect, not for perfect reproducibility.
  - --drive-checkpoint-dir optionally copies best.pth to a second location
    (e.g. a mounted Google Drive path) every time a new best is found, so a
    Colab session dying doesn't lose progress living only on the ephemeral
    local runtime disk. Copies only on improvement, not every epoch, since
    each checkpoint is ~343MB and Drive's mount is much slower than local
    disk.

Usage:
  python train_vit.py --train-dir /path/to/NWRDProcessed/train/calssification \
                       --val-dir /path/to/NWRDProcessed/val/calssification \
                       --out-dir /path/to/checkpoints

  # resuming after a disconnect at epoch 23 (i.e. epochs 0-22 already ran):
  python train_vit.py --train-dir ... --val-dir ... --out-dir /path/to/checkpoints \
                       --resume-from /path/to/checkpoints/last.pth --start-epoch 23
"""

import argparse
import os
import shutil
import sys

import numpy as np
import torch
import torch.optim as optim
from torch.utils.data import DataLoader
from torchvision import transforms
from tqdm import tqdm
from transformers import ViTForImageClassification, ViTImageProcessor

# NWRD_dataset.py lives in ../crossvit relative to this script (hpc_training/
# is a sibling of crossvit/ in the repo layout).
sys.path.append(os.path.join(os.path.dirname(__file__), "..", "crossvit"))
from NWRD_dataset import NWRD

SEED = 42
EPOCHS = 50
BATCH_SIZE = 8
LR = 3e-8
WEIGHT_DECAY = 0.001


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--train-dir", required=True, help=".../calssification folder with rust/ + non_rust/")
    ap.add_argument("--val-dir", required=True, help=".../calssification folder with rust/ + non_rust/")
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--epochs", type=int, default=EPOCHS)
    ap.add_argument("--resume-from", default=None,
                     help="Path to a checkpoint (e.g. last.pth) to load weights from before training")
    ap.add_argument("--start-epoch", type=int, default=0,
                     help="Epoch number to resume at (only matters for the printed/logged epoch count "
                          "and total-epochs loop bound; optimizer state is not restored)")
    ap.add_argument("--drive-checkpoint-dir", default=None,
                     help="Optional second location to copy best.pth to on every improvement "
                          "(e.g. a mounted Google Drive path, for surviving a disconnect)")
    args = ap.parse_args()

    os.makedirs(args.out_dir, exist_ok=True)

    torch.manual_seed(SEED)
    np.random.seed(SEED)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(SEED)
        torch.backends.cudnn.deterministic = True
        torch.backends.cudnn.benchmark = False

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"device: {device}")

    os.environ.setdefault("WANDB_PROJECT", "crossvit_rust_classifier_new")
    if not os.environ.get("WANDB_API_KEY"):
        print("WANDB_API_KEY not set, running with WANDB_MODE=offline "
              "(sync later with `wandb sync` if you want the run on wandb.ai)")
        os.environ.setdefault("WANDB_MODE", "offline")
    import wandb
    wandb.init()

    transformations = transforms.Compose([
        transforms.Resize((224, 224)),
        transforms.ToTensor(),  # rescales to [0,1] -- required before do_rescale=False below
    ])
    train_ds = NWRD(root_dir=args.train_dir, train=True, transform=transformations)
    val_ds = NWRD(root_dir=args.val_dir, train=False, transform=transformations)
    train_loader = DataLoader(train_ds, batch_size=BATCH_SIZE, shuffle=True)
    val_loader = DataLoader(val_ds, batch_size=BATCH_SIZE, shuffle=True)
    print(f"train: {len(train_ds)} patches, val: {len(val_ds)} patches")

    processor = ViTImageProcessor.from_pretrained("google/vit-base-patch16-224")
    model = ViTForImageClassification.from_pretrained("google/vit-base-patch16-224")
    model.classifier = torch.nn.Linear(model.config.hidden_size, 2)
    model.to(device)

    if args.resume_from:
        print(f"Resuming weights from {args.resume_from}")
        resumed = torch.load(args.resume_from, map_location=device, weights_only=False)
        if hasattr(resumed, "state_dict"):
            model.load_state_dict(resumed.state_dict())
        else:
            model.load_state_dict(resumed)

    if args.drive_checkpoint_dir:
        os.makedirs(args.drive_checkpoint_dir, exist_ok=True)

    optimizer = optim.SGD(model.parameters(), lr=LR, weight_decay=WEIGHT_DECAY)
    criterion = torch.nn.CrossEntropyLoss()

    best_val_loss = float("inf")
    for epoch in range(args.start_epoch, args.epochs):
        model.train()
        train_losses = []
        loop = tqdm(enumerate(train_loader), total=len(train_loader))
        for batch_idx, (images, labels) in loop:
            # ToTensor() above already rescaled to [0,1] -- do_rescale=False here
            # is correct ONLY because of that. See Status.md's do_rescale writeup
            # for what goes wrong if this pairing is broken.
            inputs = processor(images=images, return_tensors="pt", do_rescale=False).to(device)
            labels = labels.to(device)

            optimizer.zero_grad()
            outputs = model(**inputs)
            logits = outputs.logits
            loss = criterion(logits, labels)
            train_losses.append(loss.item())
            loss.backward()
            optimizer.step()
            loop.set_description(f"Epoch {epoch} train Loss {np.mean(train_losses):.4f}")

        train_loss = float(np.mean(train_losses))
        print(f"Epoch {epoch} Train Loss {train_loss}")
        wandb.log({"train_loss": train_loss, "epoch": epoch})

        model.eval()
        val_losses = []
        loop = tqdm(enumerate(val_loader), total=len(val_loader))
        with torch.no_grad():
            for batch_idx, (images, labels) in loop:
                inputs = processor(images=images, return_tensors="pt", do_rescale=False).to(device)
                labels = labels.to(device)
                outputs = model(**inputs)
                loss = criterion(outputs.logits, labels)
                val_losses.append(loss.item())
                loop.set_description(f"Epoch {epoch} Val Loss {np.mean(val_losses):.4f}")

        val_loss = float(np.mean(val_losses))
        wandb.log({"val_loss": val_loss, "epoch": epoch})

        if val_loss < best_val_loss:
            best_val_loss = val_loss
            best_path = os.path.join(args.out_dir, "best.pth")
            torch.save(model, best_path)
            print(f"New best val loss {val_loss:.4f} -- saved best.pth")
            if args.drive_checkpoint_dir:
                shutil.copy(best_path, os.path.join(args.drive_checkpoint_dir, "best.pth"))
                print(f"Copied best.pth to {args.drive_checkpoint_dir}")

        last_path = os.path.join(args.out_dir, "last.pth")
        torch.save(model, last_path)
        if args.drive_checkpoint_dir:
            shutil.copy(last_path, os.path.join(args.drive_checkpoint_dir, "last.pth"))
            with open(os.path.join(args.drive_checkpoint_dir, "last_epoch.txt"), "w") as f:
                f.write(str(epoch))
        if device.type == "cuda":
            torch.cuda.empty_cache()

    print(f"Done. Best val loss: {best_val_loss:.4f}. Checkpoints in {args.out_dir}")


if __name__ == "__main__":
    main()
