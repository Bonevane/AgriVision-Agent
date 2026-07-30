"""
Trains PDSNets-style LinkNet+ResNet18 (via segmentation_models_pytorch, which
gives 11.66M params -- close to PDSNets' own documented x1.0 variant's
11.53M) on the NWRD rust patches produced by prepare_data.py.

Standard single-image binary segmentation loss (BCE + Dice), NOT DCFM's
group-based IoU + self-contrastive loss -- PDSNets has no cross-patch
comparison mechanism, see conversation history for why that's expected and
correct, not a shortcut.

v2: added weight decay (AdamW), ReduceLROnPlateau, and early stopping. The
first real run (Adam, fixed lr=1e-3, no weight decay, no schedule) overfit
fast -- train_loss kept falling smoothly to ~0.04 while val_loss bottomed
out at epoch 7 (0.2873) and climbed back past its epoch-1 value by epoch 70.
That epoch-7 checkpoint still scored F1=0.629/IoU=0.459 against the real
eval harness (98.7%/97.5% of DCFM's paper numbers) -- strong, but the
question this version is meant to answer is whether a properly-regularized
run reaches further before val loss turns around, or plateaus at roughly
the same place.

ReduceLROnPlateau (not a fixed decay schedule) specifically watches val_loss
and cuts the LR by --lr-factor once it stalls for --lr-patience epochs --
targeted at the exact "step size too big for where training's at" pattern
the first run showed, rather than decaying blindly on a timer. Early
stopping's --patience should be several multiples of --lr-patience so the
run survives a few LR cuts before giving up.

Default settings are smoke-test settings (few epochs, small CPU-friendly
batch) -- not the real training run.

Usage (smoke test):
    python train.py --data ./pds_data --epochs 2 --device cpu

Usage (real run, Colab):
    python train.py --data ./pds_data_augmented --epochs 100 --device cuda --batch 32 \
        --weight-decay 1e-4 --patience 10 \
        --drive-checkpoint-dir /content/drive/MyDrive/pdsnets_checkpoints

Resume after a disconnect:
    python train.py --data ./pds_data_augmented --epochs 100 --device cuda \
        --resume-from /content/drive/MyDrive/pdsnets_checkpoints/last.pth
"""

import argparse
import shutil
import sys
import time
from pathlib import Path

import torch
import torch.nn as nn
import segmentation_models_pytorch as smp
from torch.utils.data import DataLoader

sys.path.insert(0, str(Path(__file__).parent))
from dataset import PDSNetsPatchDataset  # noqa: E402


class BCEDiceLoss(nn.Module):
    def __init__(self, bce_weight: float = 0.5, smooth: float = 1.0):
        super().__init__()
        self.bce = nn.BCEWithLogitsLoss()
        self.bce_weight = bce_weight
        self.smooth = smooth

    def forward(self, logits, target):
        bce_loss = self.bce(logits, target)

        probs = torch.sigmoid(logits)
        probs_flat = probs.view(probs.size(0), -1)
        target_flat = target.view(target.size(0), -1)
        intersection = (probs_flat * target_flat).sum(dim=1)
        dice = (2.0 * intersection + self.smooth) / (probs_flat.sum(dim=1) + target_flat.sum(dim=1) + self.smooth)
        dice_loss = 1.0 - dice.mean()

        return self.bce_weight * bce_loss + (1 - self.bce_weight) * dice_loss


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", default="./pds_data", help="Root dir from prepare_data.py's --out.")
    parser.add_argument("--epochs", type=int, default=2, help="Smoke-test default: 2. Real run: 100 (max, early stopping usually ends it sooner).")
    parser.add_argument("--batch", type=int, default=8)
    parser.add_argument("--lr", type=float, default=1e-3)
    parser.add_argument("--weight-decay", type=float, default=1e-4, help="AdamW weight decay. 0 to disable.")
    parser.add_argument("--lr-patience", type=int, default=5, help="Cut LR by --lr-factor after this many epochs with no val_loss improvement.")
    parser.add_argument("--lr-factor", type=float, default=0.5, help="Multiplicative LR cut applied by ReduceLROnPlateau.")
    parser.add_argument(
        "--patience",
        type=int,
        default=20,
        help="Fully stop if val_loss doesn't improve for this many epochs -- should be several multiples of "
        "--lr-patience, so the run survives a few LR cuts before giving up rather than stopping right as the "
        "first cut might have started helping. 0 to disable early stopping.",
    )
    parser.add_argument("--device", default="cpu")
    parser.add_argument("--out", default="./checkpoints")
    parser.add_argument("--resume-from", default=None, help="Path to a last.pth saved by a previous run.")
    parser.add_argument(
        "--drive-checkpoint-dir",
        default=None,
        help="If set, last.pth/best.pth are also copied here every epoch (Colab-disconnect resilience, "
        "same pattern as hpc_training/train_vit.py's --drive-checkpoint-dir).",
    )
    args = parser.parse_args()

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    drive_dir = Path(args.drive_checkpoint_dir) if args.drive_checkpoint_dir else None
    if drive_dir:
        drive_dir.mkdir(parents=True, exist_ok=True)

    device = torch.device(args.device)

    train_ds = PDSNetsPatchDataset(args.data, "train")
    val_ds = PDSNetsPatchDataset(args.data, "val")
    print(f"train patches: {len(train_ds)}, val patches: {len(val_ds)}")

    train_loader = DataLoader(train_ds, batch_size=args.batch, shuffle=True, num_workers=0)
    val_loader = DataLoader(val_ds, batch_size=args.batch, shuffle=False, num_workers=0)

    model = smp.Linknet(encoder_name="resnet18", encoder_weights="imagenet", in_channels=3, classes=1, activation=None)
    model = model.to(device)

    criterion = BCEDiceLoss()
    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=args.weight_decay)
    # ReduceLROnPlateau (not a fixed schedule like CosineAnnealingLR) -- watches val_loss and
    # only cuts the LR when it actually stalls, rather than decaying blindly on a timer. Chosen
    # specifically because the first run's overfitting pattern (val_loss bottoming at epoch 7,
    # train_loss still falling smoothly for 60+ more epochs) is exactly the "step size too big
    # for where it's at" signature this is meant to catch and react to.
    scheduler = torch.optim.lr_scheduler.ReduceLROnPlateau(
        optimizer, mode="min", factor=args.lr_factor, patience=args.lr_patience
    )

    start_epoch = 0
    best_val_loss = float("inf")
    epochs_since_improvement = 0

    if args.resume_from:
        print(f"Resuming from {args.resume_from}", flush=True)
        ckpt = torch.load(args.resume_from, map_location=device)
        model.load_state_dict(ckpt["model_state_dict"])
        optimizer.load_state_dict(ckpt["optimizer_state_dict"])
        scheduler.load_state_dict(ckpt["scheduler_state_dict"])
        start_epoch = ckpt["epoch"] + 1
        best_val_loss = ckpt["best_val_loss"]
        epochs_since_improvement = ckpt.get("epochs_since_improvement", 0)
        print(f"Resumed at epoch {start_epoch}, best_val_loss so far: {best_val_loss:.4f}", flush=True)

    for epoch in range(start_epoch, args.epochs):
        model.train()
        train_loss = 0.0
        t0 = time.time()
        for images, masks in train_loader:
            images, masks = images.to(device), masks.to(device)
            optimizer.zero_grad()
            logits = model(images)
            loss = criterion(logits, masks)
            loss.backward()
            optimizer.step()
            train_loss += loss.item() * images.size(0)
        train_loss /= len(train_ds)

        model.eval()
        val_loss = 0.0
        with torch.no_grad():
            for images, masks in val_loader:
                images, masks = images.to(device), masks.to(device)
                logits = model(images)
                loss = criterion(logits, masks)
                val_loss += loss.item() * images.size(0)
        val_loss /= len(val_ds)

        lr_before = optimizer.param_groups[0]["lr"]
        scheduler.step(val_loss)  # ReduceLROnPlateau takes the metric directly, unlike CosineAnnealingLR
        current_lr = optimizer.param_groups[0]["lr"]
        if current_lr < lr_before:
            print(f"  LR cut: {lr_before:.2e} -> {current_lr:.2e} (val_loss plateaued for {args.lr_patience} epochs)", flush=True)

        elapsed = time.time() - t0
        improved = val_loss < best_val_loss
        print(
            f"epoch {epoch+1}/{args.epochs}: train_loss={train_loss:.4f} val_loss={val_loss:.4f} "
            f"lr={current_lr:.2e} {'(improved)' if improved else f'(no improvement, {epochs_since_improvement+1} in a row)'} "
            f"({elapsed:.1f}s)",
            flush=True,
        )

        # last.pth carries full resume state (model+optimizer+scheduler+epoch+best_val_loss).
        # best.pth is a plain state_dict only -- eval_pdsnets.py loads it directly via
        # model.load_state_dict(torch.load(...)), no resume metadata needed for eval.
        torch.save(
            {
                "model_state_dict": model.state_dict(),
                "optimizer_state_dict": optimizer.state_dict(),
                "scheduler_state_dict": scheduler.state_dict(),
                "epoch": epoch,
                "best_val_loss": best_val_loss,
                "epochs_since_improvement": epochs_since_improvement,
            },
            out_dir / "last.pth",
        )
        if improved:
            best_val_loss = val_loss
            epochs_since_improvement = 0
            torch.save(model.state_dict(), out_dir / "best.pth")
        else:
            epochs_since_improvement += 1

        if drive_dir:
            shutil.copy(out_dir / "last.pth", drive_dir / "last.pth")
            if (out_dir / "best.pth").exists():
                shutil.copy(out_dir / "best.pth", drive_dir / "best.pth")

        if args.patience > 0 and epochs_since_improvement >= args.patience:
            print(
                f"\nEarly stopping: no val_loss improvement for {args.patience} epochs "
                f"(best was {best_val_loss:.4f}). Stopping at epoch {epoch+1}/{args.epochs}.",
                flush=True,
            )
            break

    print(f"\nDone. Best val loss: {best_val_loss:.4f}. Checkpoints in {out_dir}")


if __name__ == "__main__":
    main()
