"""
Fine-tunes any of the 5 lightweight ViT-classifier candidates (MobileNetV4,
RepViT, StarNet, EfficientViT, FastViT) via timm on the same rust/non-rust
patch classification task as the retrained ViT-base (Table 3).

One shared, parameterized script rather than 5 near-duplicates: all 5
candidates are plain timm.create_model(..., num_classes=2) backbones with
an identical training interface (same loss, same data, same optimizer
shape) -- unlike the 4 segmentation candidates, which were genuinely
different architectures/repos with different I/O shapes.

Regularization recipe matches the segmentation candidates' v2 recipe
(AdamW + weight_decay + ReduceLROnPlateau + early stopping), NOT the
original ViT script's SGD/lr=3e-8/50-fixed-epochs recipe -- that recipe
was reverse-engineered to match the paper's own Table 2 hyperparameters
for a full ViT-base fine-tune specifically, and Status.md already notes
it was found too low to converge in reasonable time and had to be
manually raised. These are much smaller backbones (2-5M vs ViT's 86M
params) being fine-tuned from ImageNet pretraining, not the same
fine-tuning problem, so the segmentation candidates' proven-working
recipe is the sounder default here.

Preprocessing (input size, resize, ImageNet mean/std) is pulled from each
model's OWN pretrained config via timm.data.resolve_data_config, not
hardcoded -- the 5 candidates don't all expect the same input size/norm.

Usage (smoke test):
    python train.py --timm-model efficientvit_b0.r224_in1k \
        --train-dir shared_data/train/calssification \
        --val-dir shared_data/val/calssification \
        --epochs 2 --device cpu

Usage (real run, Colab):
    python train.py --timm-model efficientvit_b0.r224_in1k \
        --train-dir /content/wheat_cls/train/calssification \
        --val-dir /content/wheat_cls/val/calssification \
        --epochs 100 --device cuda --batch 32 \
        --drive-checkpoint-dir /content/drive/MyDrive/classifier_checkpoints/efficientvit_b0
"""

import argparse
import shutil
from pathlib import Path

import timm
import torch
import torch.nn as nn
from torch.utils.data import DataLoader

from dataset import RustPatchClassificationDataset


def build_model_and_transforms(timm_model: str, pretrained: bool = True):
    model = timm.create_model(timm_model, pretrained=pretrained, num_classes=2)
    data_config = timm.data.resolve_data_config({}, model=model)
    train_transform = timm.data.create_transform(**data_config, is_training=True)
    eval_transform = timm.data.create_transform(**data_config, is_training=False)
    return model, train_transform, eval_transform


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--timm-model", required=True,
                         help="e.g. mobilenetv4_conv_small.e2400_r224_in1k, repvit_m0_9.dist_300e_in1k, "
                              "starnet_s1.in1k, efficientvit_b0.r224_in1k, fastvit_t8.apple_in1k")
    parser.add_argument("--train-dir", default="shared_data/train/calssification")
    parser.add_argument("--val-dir", default="shared_data/val/calssification")
    parser.add_argument("--epochs", type=int, default=2)
    parser.add_argument("--batch", type=int, default=32)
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

    model, train_transform, eval_transform = build_model_and_transforms(args.timm_model)
    model = model.to(device)
    print(f"Model: {args.timm_model} -- {sum(p.numel() for p in model.parameters())/1e6:.2f}M params")

    train_ds = RustPatchClassificationDataset(args.train_dir, transform=train_transform)
    val_ds = RustPatchClassificationDataset(args.val_dir, transform=eval_transform)
    print(f"train patches: {len(train_ds)}, val patches: {len(val_ds)}")

    train_loader = DataLoader(train_ds, batch_size=args.batch, shuffle=True, num_workers=0)
    val_loader = DataLoader(val_ds, batch_size=args.batch, shuffle=False, num_workers=0)

    criterion = nn.CrossEntropyLoss()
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
        train_correct = 0
        for images, labels in train_loader:
            images, labels = images.to(device), labels.to(device)
            optimizer.zero_grad()
            logits = model(images)
            loss = criterion(logits, labels)
            loss.backward()
            optimizer.step()
            train_loss += loss.item() * images.size(0)
            train_correct += (logits.argmax(dim=1) == labels).sum().item()
        train_loss /= len(train_ds)
        train_acc = train_correct / len(train_ds)

        model.eval()
        val_loss = 0.0
        val_correct = 0
        with torch.no_grad():
            for images, labels in val_loader:
                images, labels = images.to(device), labels.to(device)
                logits = model(images)
                loss = criterion(logits, labels)
                val_loss += loss.item() * images.size(0)
                val_correct += (logits.argmax(dim=1) == labels).sum().item()
        val_loss /= len(val_ds)
        val_acc = val_correct / len(val_ds)

        lr_before = optimizer.param_groups[0]["lr"]
        scheduler.step(val_loss)
        current_lr = optimizer.param_groups[0]["lr"]
        if current_lr < lr_before:
            print(f"  LR cut: {lr_before:.2e} -> {current_lr:.2e} (val_loss plateaued for {args.lr_patience} epochs)", flush=True)

        improved = val_loss < best_val_loss
        print(
            f"epoch {epoch+1}/{args.epochs}: train_loss={train_loss:.4f} train_acc={train_acc:.4f} "
            f"val_loss={val_loss:.4f} val_acc={val_acc:.4f} lr={current_lr:.2e} "
            f"{'(improved)' if improved else f'(no improvement, {epochs_since_improvement+1} in a row)'}",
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
                "timm_model": args.timm_model,
            },
            out_dir / "last.pth",
        )
        if improved:
            best_val_loss = val_loss
            epochs_since_improvement = 0
            torch.save({"model_state_dict": model.state_dict(), "timm_model": args.timm_model}, out_dir / "best.pth")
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
