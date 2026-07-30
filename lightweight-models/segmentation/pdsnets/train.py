"""
Trains PDSNets-style LinkNet+ResNet18 (via segmentation_models_pytorch, which
gives 11.66M params -- close to PDSNets' own documented x1.0 variant's
11.53M) on the NWRD rust patches produced by prepare_data.py.

Standard single-image binary segmentation loss (BCE + Dice), NOT DCFM's
group-based IoU + self-contrastive loss -- PDSNets has no cross-patch
comparison mechanism, see conversation history for why that's expected and
correct, not a shortcut.

Default settings are smoke-test settings (few epochs, small CPU-friendly
batch) -- not the real training run.

Usage (smoke test):
    python train.py --data ./pds_data --epochs 2 --device cpu

Usage (real run, Colab):
    python train.py --data ./pds_data_augmented --epochs 100 --device cuda --batch 32 \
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
    parser.add_argument("--epochs", type=int, default=2, help="Smoke-test default: 2. Real run: 100.")
    parser.add_argument("--batch", type=int, default=8)
    parser.add_argument("--lr", type=float, default=1e-3)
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
    optimizer = torch.optim.Adam(model.parameters(), lr=args.lr)

    start_epoch = 0
    best_val_loss = float("inf")

    if args.resume_from:
        print(f"Resuming from {args.resume_from}", flush=True)
        ckpt = torch.load(args.resume_from, map_location=device)
        model.load_state_dict(ckpt["model_state_dict"])
        optimizer.load_state_dict(ckpt["optimizer_state_dict"])
        start_epoch = ckpt["epoch"] + 1
        best_val_loss = ckpt["best_val_loss"]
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

        elapsed = time.time() - t0
        print(f"epoch {epoch+1}/{args.epochs}: train_loss={train_loss:.4f} val_loss={val_loss:.4f} ({elapsed:.1f}s)", flush=True)

        # last.pth carries full resume state (model+optimizer+epoch+best_val_loss).
        # best.pth is a plain state_dict only -- eval_pdsnets.py loads it directly via
        # model.load_state_dict(torch.load(...)), no resume metadata needed for eval.
        torch.save(
            {
                "model_state_dict": model.state_dict(),
                "optimizer_state_dict": optimizer.state_dict(),
                "epoch": epoch,
                "best_val_loss": best_val_loss,
            },
            out_dir / "last.pth",
        )
        if val_loss < best_val_loss:
            best_val_loss = val_loss
            torch.save(model.state_dict(), out_dir / "best.pth")

        if drive_dir:
            shutil.copy(out_dir / "last.pth", drive_dir / "last.pth")
            if (out_dir / "best.pth").exists():
                shutil.copy(out_dir / "best.pth", drive_dir / "best.pth")

    print(f"\nDone. Best val loss: {best_val_loss:.4f}. Checkpoints in {out_dir}")


if __name__ == "__main__":
    main()
