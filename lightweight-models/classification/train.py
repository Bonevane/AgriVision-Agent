"""
Fine-tunes any of the 5 lightweight ViT-classifier candidates (MobileNetV4,
RepViT, StarNet, EfficientViT, FastViT) via timm on the same rust/non-rust
patch classification task as the retrained ViT-base (Table 3).

One shared, parameterized script rather than 5 near-duplicates: all 5
candidates are plain timm.create_model(..., num_classes=2) backbones with
an identical training interface (same loss, same data, same optimizer
shape) -- unlike the 4 segmentation candidates, which were genuinely
different architectures/repos with different I/O shapes.

Training recipe matches Wheat-Agent-Backend/hpc_training/train_vit.py's
methodology (SGD, weight_decay=0.001, batch_size=8, fixed 50 epochs,
CrossEntropyLoss, no LR scheduler, no early stopping) -- that recipe is
what was actually verified to work on this exact task (same data, same
classification problem). One deliberate change from train_vit.py's own
coded default: lr=3e-5, not 3e-8. Status.md's own account of the ViT-base
run found that even at what train_vit.py had settled on, train_loss barely
moved for ~25 epochs before a manual bump; 3e-5 is the value that actually
converged for ViT-base and is used here as the starting default instead of
rediscovering the same stall.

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
        --epochs 50 --device cuda \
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

SEED = 42
EPOCHS = 50
BATCH_SIZE = 8
LR = 3e-5
WEIGHT_DECAY = 0.001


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
    parser.add_argument("--epochs", type=int, default=EPOCHS)
    parser.add_argument("--batch", type=int, default=BATCH_SIZE)
    parser.add_argument("--lr", type=float, default=LR,
                         help="3e-5, not train_vit.py's coded 3e-8 -- see module docstring. Watch the first few "
                              "epochs' train_loss; if it's flat like ViT-base's was even at this LR, a further "
                              "manual bump is the known fix, not a longer wait.")
    parser.add_argument("--weight-decay", type=float, default=WEIGHT_DECAY)
    parser.add_argument("--device", default="cpu")
    parser.add_argument("--out", default="./checkpoints")
    parser.add_argument("--resume-from", default=None,
                         help="Path to a checkpoint (e.g. last.pth) to load weights from before training. "
                              "Weights only, matching train_vit.py's own approximate-resume behavior -- "
                              "optimizer state is never saved/restored (this recipe has no scheduler state to "
                              "lose either way).")
    parser.add_argument("--start-epoch", type=int, default=0)
    parser.add_argument("--drive-checkpoint-dir", default=None,
                         help="Optional second location to copy best.pth/last.pth to on every improvement/epoch "
                              "(e.g. a mounted Google Drive path, for surviving a disconnect).")
    args = parser.parse_args()

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    drive_dir = Path(args.drive_checkpoint_dir) if args.drive_checkpoint_dir else None
    if drive_dir:
        drive_dir.mkdir(parents=True, exist_ok=True)

    torch.manual_seed(SEED)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(SEED)

    device = torch.device(args.device)

    model, train_transform, eval_transform = build_model_and_transforms(args.timm_model)
    model = model.to(device)
    print(f"Model: {args.timm_model} -- {sum(p.numel() for p in model.parameters())/1e6:.2f}M params", flush=True)

    if args.resume_from:
        print(f"Resuming weights from {args.resume_from}", flush=True)
        resumed = torch.load(args.resume_from, map_location=device)
        if isinstance(resumed, dict) and "model_state_dict" in resumed:
            model.load_state_dict(resumed["model_state_dict"])
        else:
            model.load_state_dict(resumed)

    train_ds = RustPatchClassificationDataset(args.train_dir, transform=train_transform)
    val_ds = RustPatchClassificationDataset(args.val_dir, transform=eval_transform)
    print(f"train patches: {len(train_ds)}, val patches: {len(val_ds)}", flush=True)

    train_loader = DataLoader(train_ds, batch_size=args.batch, shuffle=True, num_workers=0)
    val_loader = DataLoader(val_ds, batch_size=args.batch, shuffle=False, num_workers=0)

    criterion = nn.CrossEntropyLoss()
    optimizer = torch.optim.SGD(model.parameters(), lr=args.lr, weight_decay=args.weight_decay)

    best_val_loss = float("inf")
    for epoch in range(args.start_epoch, args.epochs):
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

        improved = val_loss < best_val_loss
        print(
            f"epoch {epoch+1}/{args.epochs}: train_loss={train_loss:.4f} train_acc={train_acc:.4f} "
            f"val_loss={val_loss:.4f} val_acc={val_acc:.4f} {'(improved)' if improved else ''}",
            flush=True,
        )

        torch.save({"model_state_dict": model.state_dict(), "epoch": epoch, "timm_model": args.timm_model},
                    out_dir / "last.pth")
        if improved:
            best_val_loss = val_loss
            torch.save({"model_state_dict": model.state_dict(), "timm_model": args.timm_model}, out_dir / "best.pth")

        if drive_dir:
            shutil.copy(out_dir / "last.pth", drive_dir / "last.pth")
            if (out_dir / "best.pth").exists():
                shutil.copy(out_dir / "best.pth", drive_dir / "best.pth")
            with open(drive_dir / "last_epoch.txt", "w") as f:
                f.write(str(epoch))

        if device.type == "cuda":
            torch.cuda.empty_cache()

    print(f"\nDone. Best val loss: {best_val_loss:.4f}. Checkpoints in {out_dir}")


if __name__ == "__main__":
    main()
