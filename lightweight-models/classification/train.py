"""
Fine-tunes any of the 5 lightweight ViT-classifier candidates (MobileNetV4,
RepViT, StarNet, EfficientViT, FastViT) via timm on the same rust/non-rust
patch classification task as the retrained ViT-base (Table 3).

One shared, parameterized script rather than 5 near-duplicates: all 5
candidates are plain timm.create_model(..., num_classes=2) backbones with
an identical training interface (same loss, same data, same optimizer
shape) -- unlike the 4 segmentation candidates, which were genuinely
different architectures/repos with different I/O shapes.

Two selectable recipes via --recipe:

  sgd (default) -- matches Wheat-Agent-Backend/hpc_training/train_vit.py's
    methodology (SGD, weight_decay=0.001, batch_size=8, fixed 50 epochs,
    no LR scheduler, no early stopping), the recipe verified to work on
    this exact task. lr=3e-5 by default, not train_vit.py's coded 3e-8 --
    Status.md's account of the ViT-base run found train_loss barely moved
    for ~25 epochs even at that value, so 3e-5 is used as the starting
    point instead of rediscovering the same stall.

  adamw -- the segmentation candidates' recipe (AdamW + weight_decay +
    ReduceLROnPlateau + early stopping). Kept available because results
    differ per candidate: RepViT's full 50-epoch sgd run (F1=0.582) scored
    BELOW its own 2-epoch adamw smoke test (F1=0.601), while EfficientViT's
    sgd run has been climbing steadily (0.667 at epoch 4 -> 0.691 at epoch
    26). Which recipe wins isn't the same answer for every architecture,
    so both are one flag apart rather than requiring two separate scripts.

Preprocessing (input size, resize, ImageNet mean/std) is pulled from each
model's OWN pretrained config via timm.data.resolve_data_config, not
hardcoded -- the 5 candidates don't all expect the same input size/norm.

Usage (smoke test):
    python train.py --timm-model efficientvit_b0.r224_in1k \
        --train-dir shared_data/train/calssification \
        --val-dir shared_data/val/calssification \
        --epochs 2 --device cpu

Usage (real run, Colab, sgd recipe):
    python train.py --timm-model repvit_m0_9.dist_300e_in1k \
        --train-dir /content/wheat_cls/train/calssification \
        --val-dir /content/wheat_cls/val/calssification \
        --recipe sgd --epochs 50 --device cuda \
        --drive-checkpoint-dir /content/drive/MyDrive/classifier_checkpoints/repvit_m0_9

Usage (real run, Colab, adamw recipe):
    python train.py --timm-model repvit_m0_9.dist_300e_in1k \
        --train-dir /content/wheat_cls/train/calssification \
        --val-dir /content/wheat_cls/val/calssification \
        --recipe adamw --epochs 100 --device cuda \
        --drive-checkpoint-dir /content/drive/MyDrive/classifier_checkpoints/repvit_m0_9_adamw
"""

import argparse
import shutil
from pathlib import Path

import numpy as np
import timm
import torch
import torch.nn as nn
from torch.utils.data import DataLoader
from torchvision import transforms

from dataset import RustPatchClassificationDataset

SEED = 42

# Per-recipe defaults -- deliberately NOT shared, the two optimizers operate
# at very different LR scales (SGD here is ~1000x smaller than AdamW's).
RECIPE_DEFAULTS = {
    "sgd": dict(epochs=50, batch=8, lr=3e-5, weight_decay=0.001),
    "adamw": dict(epochs=100, batch=32, lr=1e-4, weight_decay=1e-4),
}


def build_model_and_transforms(timm_model: str, pretrained: bool = True):
    model = timm.create_model(timm_model, pretrained=pretrained, num_classes=2)
    data_config = timm.data.resolve_data_config({}, model=model)
    # NOT is_training=True: timm's default training transform applies
    # RandomResizedCrop(scale=(0.08, 1.0)), which crops a random 8-100% area
    # of the patch and resizes it back up. Every patch's rust/non-rust label
    # was fixed once, from the WHOLE patch, during offline preprocessing
    # (see hpc_training/preprocess.py) -- a "rust" patch cropped down to a
    # corner can easily show zero rust pixels while still being labeled
    # rust, silently corrupting the label fresh every epoch.
    #
    # NOT timm's own is_training=False eval transform either: that resizes UP
    # past the target size (e.g. 224 -> 248 for ViT-Tiny, 235 for EfficientViT,
    # 284 for FastViT) then center-crops back down -- a resize-then-crop
    # "test-time zoom" meant for raw images larger than the model's input
    # size. Our patches are ALREADY exactly the model's target size (224x224,
    # or 256x256 for FastViT) straight out of nwrd_patch_dataset.py's
    # create_patches_original -- there's nothing to crop away, and doing it
    # anyway measurably hurts: eval-time removal of just this crop step gave
    # +0.004 to +0.050 F1 across all 8 candidates (ViT-Tiny: 0.698 -> 0.745,
    # Aug 2026 session). Matches train_vit.py's own plain Resize+ToTensor (no
    # crop) for the verified ViT-base retrain. Model's own mean/std are kept
    # as-is -- only the crop is removed, not normalization.
    target_size = data_config["input_size"][-1]  # square H==W for all 8 candidates
    transform = transforms.Compose([
        transforms.Resize((target_size, target_size), interpolation=transforms.InterpolationMode.BICUBIC),
        transforms.ToTensor(),
        transforms.Normalize(mean=data_config["mean"], std=data_config["std"]),
    ])
    return model, transform, transform


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--timm-model", required=True,
                         help="e.g. mobilenetv4_conv_small.e2400_r224_in1k, repvit_m0_9.dist_300e_in1k, "
                              "starnet_s1.in1k, efficientvit_b0.r224_in1k, fastvit_t8.apple_in1k")
    parser.add_argument("--train-dir", default="shared_data/train/calssification")
    parser.add_argument("--val-dir", default="shared_data/val/calssification")
    parser.add_argument("--recipe", choices=["sgd", "adamw"], default="sgd",
                         help="sgd = train_vit.py's verified methodology (fixed LR, no scheduler, no early "
                              "stopping). adamw = the segmentation candidates' AdamW+ReduceLROnPlateau+"
                              "early-stopping recipe. See module docstring for why both exist.")
    parser.add_argument("--epochs", type=int, default=None, help="Default depends on --recipe (sgd: 50, adamw: 100).")
    parser.add_argument("--batch", type=int, default=None, help="Default depends on --recipe (sgd: 8, adamw: 32).")
    parser.add_argument("--lr", type=float, default=None,
                         help="Default depends on --recipe (sgd: 3e-5, adamw: 1e-3). For sgd: watch the first "
                              "few epochs' train_loss -- if it's flat, a manual bump is the known fix, not a "
                              "longer wait.")
    parser.add_argument("--weight-decay", type=float, default=None,
                         help="Default depends on --recipe (sgd: 0.001, adamw: 1e-4).")
    parser.add_argument("--lr-patience", type=int, default=5, help="adamw only: epochs of no improvement before an LR cut.")
    parser.add_argument("--lr-factor", type=float, default=0.5, help="adamw only: LR multiplier on plateau.")
    parser.add_argument("--patience", type=int, default=20, help="adamw only: epochs of no improvement before stopping. 0 disables.")
    parser.add_argument("--device", default="cpu")
    parser.add_argument("--out", default="./checkpoints")
    parser.add_argument("--resume-from", default=None,
                         help="Path to a checkpoint (e.g. last.pth) to load weights from before training. "
                              "Weights only -- optimizer/scheduler state is never saved/restored, matching "
                              "train_vit.py's own approximate-resume behavior for the sgd recipe. For adamw, "
                              "this means a resumed run restarts its ReduceLROnPlateau/early-stopping state "
                              "from scratch, not from where it left off.")
    parser.add_argument("--start-epoch", type=int, default=0)
    parser.add_argument("--drive-checkpoint-dir", default=None,
                         help="Optional second location to copy best.pth/last.pth to on every improvement/epoch "
                              "(e.g. a mounted Google Drive path, for surviving a disconnect).")
    args = parser.parse_args()

    defaults = RECIPE_DEFAULTS[args.recipe]
    epochs = args.epochs if args.epochs is not None else defaults["epochs"]
    batch = args.batch if args.batch is not None else defaults["batch"]
    lr = args.lr if args.lr is not None else defaults["lr"]
    weight_decay = args.weight_decay if args.weight_decay is not None else defaults["weight_decay"]

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    drive_dir = Path(args.drive_checkpoint_dir) if args.drive_checkpoint_dir else None
    if drive_dir:
        drive_dir.mkdir(parents=True, exist_ok=True)

    torch.manual_seed(SEED)
    np.random.seed(SEED)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(SEED)
        torch.backends.cudnn.deterministic = True
        torch.backends.cudnn.benchmark = False

    device = torch.device(args.device)

    model, train_transform, eval_transform = build_model_and_transforms(args.timm_model)
    model = model.to(device)
    print(f"Model: {args.timm_model} -- {sum(p.numel() for p in model.parameters())/1e6:.2f}M params "
          f"-- recipe={args.recipe} epochs={epochs} batch={batch} lr={lr} weight_decay={weight_decay}", flush=True)

    resumed_best_val_loss = float("inf")
    resumed_epochs_since_improvement = 0
    if args.resume_from:
        print(f"Resuming weights from {args.resume_from}", flush=True)
        resumed = torch.load(args.resume_from, map_location=device)
        if isinstance(resumed, dict) and "model_state_dict" in resumed:
            model.load_state_dict(resumed["model_state_dict"])
            # Restored so a resumed run doesn't treat its first post-resume
            # epoch as automatically "improved" regardless of the real
            # pre-disconnect best -- that would silently overwrite best.pth
            # with a worse checkpoint. Older checkpoints saved before this
            # fix won't have these keys; .get() falls back to a fresh start
            # rather than erroring, since that's the prior (known-imperfect)
            # behavior anyway, not a regression.
            resumed_best_val_loss = resumed.get("best_val_loss", float("inf"))
            resumed_epochs_since_improvement = resumed.get("epochs_since_improvement", 0)
            print(f"  restored best_val_loss={resumed_best_val_loss:.4f}, "
                  f"epochs_since_improvement={resumed_epochs_since_improvement}", flush=True)
        else:
            model.load_state_dict(resumed)

    train_ds = RustPatchClassificationDataset(args.train_dir, transform=train_transform)
    val_ds = RustPatchClassificationDataset(args.val_dir, transform=eval_transform)
    print(f"train patches: {len(train_ds)}, val patches: {len(val_ds)}", flush=True)

    train_loader = DataLoader(train_ds, batch_size=batch, shuffle=True, num_workers=0)
    val_loader = DataLoader(val_ds, batch_size=batch, shuffle=False, num_workers=0)

    criterion = nn.CrossEntropyLoss()
    if args.recipe == "sgd":
        optimizer = torch.optim.SGD(model.parameters(), lr=lr, weight_decay=weight_decay)
        scheduler = None
    else:
        optimizer = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=weight_decay)
        scheduler = torch.optim.lr_scheduler.ReduceLROnPlateau(
            optimizer, mode="min", factor=args.lr_factor, patience=args.lr_patience
        )

    best_val_loss = resumed_best_val_loss
    epochs_since_improvement = resumed_epochs_since_improvement
    for epoch in range(args.start_epoch, epochs):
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

        current_lr = optimizer.param_groups[0]["lr"]
        if scheduler is not None:
            lr_before = current_lr
            scheduler.step(val_loss)
            current_lr = optimizer.param_groups[0]["lr"]
            if current_lr < lr_before:
                print(f"  LR cut: {lr_before:.2e} -> {current_lr:.2e} (val_loss plateaued for {args.lr_patience} epochs)", flush=True)

        improved = val_loss < best_val_loss
        print(
            f"epoch {epoch+1}/{epochs}: train_loss={train_loss:.4f} train_acc={train_acc:.4f} "
            f"val_loss={val_loss:.4f} val_acc={val_acc:.4f} lr={current_lr:.2e} "
            f"{'(improved)' if improved else (f'(no improvement, {epochs_since_improvement+1} in a row)' if scheduler else '')}",
            flush=True,
        )

        torch.save({"model_state_dict": model.state_dict(), "epoch": epoch, "timm_model": args.timm_model,
                    "recipe": args.recipe, "best_val_loss": best_val_loss,
                    "epochs_since_improvement": epochs_since_improvement},
                    out_dir / "last.pth")
        if improved:
            best_val_loss = val_loss
            epochs_since_improvement = 0
            # epoch/val_loss included so a downloaded best.pth carries proof
            # of which epoch actually produced it -- without this, a
            # best.pth grabbed after val_loss had already plateaued for a
            # few epochs silently contains an EARLIER epoch's weights, with
            # no way to tell from the file itself. Filename-based epoch
            # tracking (e.g. "best_model_17.pth") was never reliable for
            # this reason; eval_classifier.py now prints these fields so
            # they're checkable at eval time instead of just trusted.
            torch.save({"model_state_dict": model.state_dict(), "timm_model": args.timm_model, "recipe": args.recipe,
                        "epoch": epoch, "val_loss": val_loss},
                        out_dir / "best.pth")
        else:
            epochs_since_improvement += 1

        if drive_dir:
            shutil.copy(out_dir / "last.pth", drive_dir / "last.pth")
            if (out_dir / "best.pth").exists():
                shutil.copy(out_dir / "best.pth", drive_dir / "best.pth")
            with open(drive_dir / "last_epoch.txt", "w") as f:
                f.write(str(epoch))

        if device.type == "cuda":
            torch.cuda.empty_cache()

        if scheduler is not None and args.patience > 0 and epochs_since_improvement >= args.patience:
            print(
                f"\nEarly stopping: no val_loss improvement for {args.patience} epochs "
                f"(best was {best_val_loss:.4f}). Stopping at epoch {epoch+1}/{epochs}.",
                flush=True,
            )
            break

    print(f"\nDone. Best val loss: {best_val_loss:.4f}. Checkpoints in {out_dir}")


if __name__ == "__main__":
    main()
