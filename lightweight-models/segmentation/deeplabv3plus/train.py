"""
Trains DeepLabV3+ (via segmentation_models_pytorch, ImageNet-pretrained
encoder) on the same NWRD rust patches as PDSNets/PIDNet-S.

Added as a 4th candidate specifically because it's real, ready-to-fine-tune
code with zero paper-reimplementation risk (unlike Disease-Seg/MixSeg, which
have no public code) -- accepted to be heavier in GFLOPs than PDSNets/
PIDNet-S/YOLO26-seg in exchange for that certainty. Also doubles as a
reference point against the wider literature: several PlantSeg baseline
comparisons (and DBA-DeepLab) use DeepLabV3+ with a ResNet50/101 encoder.

Same BCE+Dice loss and AdamW+weight-decay+ReduceLROnPlateau+early-stopping
regularization recipe as PDSNets' v2 / PIDNet-S's from-the-start setup --
applying the lesson from PDSNets' first run up front rather than repeating it.

Usage (smoke test):
    python train.py --data ../pdsnets/pds_data --epochs 2 --device cpu

Usage (real run, Colab):
    python train.py --data ../pdsnets/pds_data_augmented --epochs 100 --device cuda --batch 32 \
        --drive-checkpoint-dir /content/drive/MyDrive/deeplabv3plus_checkpoints
"""

import argparse
import shutil
import sys
import time
from pathlib import Path

import segmentation_models_pytorch as smp
import torch
import torch.nn as nn
from torch.utils.data import DataLoader

sys.path.insert(0, str(Path(__file__).resolve().parent))
from dataset import PDSNetsPatchDataset as NWRDPatchDataset  # noqa: E402 (local copy of PDSNets' identical loader -- kept
                                                              # self-contained in this folder so Colab upload is just
                                                              # this folder's own files, no cross-folder dependency)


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
    parser.add_argument("--data", default="../pdsnets/pds_data")
    parser.add_argument("--encoder", default="resnet50", help="segmentation_models_pytorch encoder name.")
    parser.add_argument("--epochs", type=int, default=2)
    parser.add_argument("--batch", type=int, default=8)
    parser.add_argument("--lr", type=float, default=1e-3)
    parser.add_argument("--weight-decay", type=float, default=1e-4)
    parser.add_argument("--lr-patience", type=int, default=5)
    parser.add_argument("--lr-factor", type=float, default=0.5)
    parser.add_argument("--patience", type=int, default=20)
    parser.add_argument("--device", default="cpu")
    parser.add_argument("--out", default="./checkpoints")
    parser.add_argument("--resume-from", default=None)
    parser.add_argument("--drive-checkpoint-dir", default=None)
    args = parser.parse_args()

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    drive_dir = Path(args.drive_checkpoint_dir) if args.drive_checkpoint_dir else None
    if drive_dir:
        drive_dir.mkdir(parents=True, exist_ok=True)

    device = torch.device(args.device)

    train_ds = NWRDPatchDataset(args.data, "train")
    val_ds = NWRDPatchDataset(args.data, "val")
    print(f"train patches: {len(train_ds)}, val patches: {len(val_ds)}")

    train_loader = DataLoader(train_ds, batch_size=args.batch, shuffle=True, num_workers=0)
    val_loader = DataLoader(val_ds, batch_size=args.batch, shuffle=False, num_workers=0)

    model = smp.DeepLabV3Plus(
        encoder_name=args.encoder, encoder_weights="imagenet", in_channels=3, classes=1, activation=None
    )
    model = model.to(device)

    criterion = BCEDiceLoss()
    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=args.weight_decay)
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
        scheduler.step(val_loss)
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

        torch.save(
            {
                "model_state_dict": model.state_dict(),
                "optimizer_state_dict": optimizer.state_dict(),
                "scheduler_state_dict": scheduler.state_dict(),
                "epoch": epoch,
                "best_val_loss": best_val_loss,
                "epochs_since_improvement": epochs_since_improvement,
                "encoder": args.encoder,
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
