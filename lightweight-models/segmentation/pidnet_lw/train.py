"""
Trains PIDNet-S (the official smallest variant from XuJiacong/PIDNet's real
codebase, downloaded verbatim into pidnet.py/model_utils.py) as our practical
stand-in for PIDNet-LW -- no code exists anywhere for the "-LW" compression
paper itself (P-branch conv stack cut by 1/3, redesigned Basic/BottleNeck
blocks), so guessing at an unvalidated reimplementation of an undocumented
modification would be worse than using the real, verified official small
variant directly. Same reasoning as using LinkNet+ResNet18 as a close,
real stand-in for PDSNets.

PIDNet-S measured directly on our own data: 7.62M params, 2.23 GFLOPs at
224x224 -- lighter than both PDSNets (4.06) and YOLO26-seg (9.0 fused).

Architecture note: PIDNet predicts at 1/8 input resolution (28x28 for a
224x224 input) by design (matches Cityscapes-style segmentation heads) --
upsampled back to 224x224 here before computing loss/metrics, standard
practice, not a modification of the architecture itself.

Applies the regularization lessons already learned from PDSNets' first run
(which overfit fast with a fixed LR and no weight decay) from the start,
rather than repeating that mistake: AdamW + weight decay, ReduceLROnPlateau,
early stopping.

No ImageNet-pretrained weights used -- the official repo's pretrained
weight download links are reported broken (missing maintainer Google Drive
account); training from scratch instead, same as the augmentation recipe's
own from-scratch philosophy for the domain-specific fine-tune.

Usage (smoke test):
    python train.py --data ../pdsnets/pds_data --epochs 2 --device cpu

Usage (real run, Colab):
    python train.py --data ../pdsnets/pds_data_augmented --epochs 100 --device cuda --batch 32 \
        --weight-decay 1e-4 --lr-patience 5 --patience 20 \
        --drive-checkpoint-dir /content/drive/MyDrive/pidnet_checkpoints
"""

import argparse
import shutil
import sys
import time
from pathlib import Path

import torch
import torch.nn as nn
import torch.nn.functional as F
from torch.utils.data import DataLoader

sys.path.insert(0, str(Path(__file__).parent))
from dataset import PIDNetPatchDataset  # noqa: E402
from pidnet import PIDNet  # noqa: E402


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


def forward_upsampled(model, images):
    """PIDNet-S predicts at 1/8 resolution by design -- upsample back to
    input size before loss/metric computation (standard practice, not an
    architecture change)."""
    logits_small = model(images)
    return F.interpolate(logits_small, size=images.shape[-2:], mode="bilinear", align_corners=False)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", default="../pdsnets/pds_data", help="Reuses PDSNets' prepare_data.py output.")
    parser.add_argument("--epochs", type=int, default=2, help="Smoke-test default: 2. Real run: 100 (max, early stopping usually ends it sooner).")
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

    train_ds = PIDNetPatchDataset(args.data, "train")
    val_ds = PIDNetPatchDataset(args.data, "val")
    print(f"train patches: {len(train_ds)}, val patches: {len(val_ds)}")

    train_loader = DataLoader(train_ds, batch_size=args.batch, shuffle=True, num_workers=0)
    val_loader = DataLoader(val_ds, batch_size=args.batch, shuffle=False, num_workers=0)

    model = PIDNet(m=2, n=3, num_classes=1, planes=32, ppm_planes=96, head_planes=128, augment=False)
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
            logits = forward_upsampled(model, images)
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
                logits = forward_upsampled(model, images)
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
