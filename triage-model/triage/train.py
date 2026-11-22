"""Fine-tune a small ImageNet-pretrained model on data/manifest.csv.

    python -m triage.train --model mobilenetv3_large_100 --epochs 30
    python -m triage.train --model efficientnet_lite0 --epochs 30
    python -m triage.train --model vit_tiny_patch16_224.augreg_in21k_ft_in1k --epochs 30

Saves runs/<run>/best.pt (best validation macro-F1) and runs/<run>/history.json.
Classes with no training images are left out of the model.
"""

from __future__ import annotations

import argparse
import json
import math
import time
from collections import Counter

import numpy as np
import timm
import torch
from torch import nn
from torch.utils.data import DataLoader, WeightedRandomSampler

from .config import ROOT, load_classes
from .data import ManifestDataset, eval_transform, read_manifest, train_transform
from .metrics import softmax, summary


def pick_device(name: str) -> torch.device:
    if name != "auto":
        return torch.device(name)
    if torch.cuda.is_available():
        return torch.device("cuda")
    if torch.backends.mps.is_available():
        return torch.device("mps")
    return torch.device("cpu")


@torch.no_grad()
def predict(model, loader, device) -> tuple[np.ndarray, np.ndarray]:
    model.eval()
    logits, ys = [], []
    for x, y in loader:
        logits.append(model(x.to(device)).float().cpu())
        ys.append(y)
    return torch.cat(ys).numpy(), softmax(torch.cat(logits).numpy())


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", default="mobilenetv3_large_100")
    ap.add_argument("--epochs", type=int, default=30)
    ap.add_argument("--batch-size", type=int, default=64)
    ap.add_argument("--lr", type=float, default=5e-4)
    ap.add_argument("--weight-decay", type=float, default=0.05)
    ap.add_argument("--label-smoothing", type=float, default=0.1)
    ap.add_argument("--workers", type=int, default=4)
    ap.add_argument("--device", default="auto")
    ap.add_argument("--run", default=None, help="run name (default: model name)")
    ap.add_argument("--no-pretrained", action="store_true", help="random init (smoke tests only)")
    ap.add_argument("--max-steps", type=int, default=0, help="stop each epoch early (smoke tests only)")
    args = ap.parse_args()

    torch.manual_seed(0)
    device = pick_device(args.device)
    rows = read_manifest()
    train_rows = [r for r in rows if r["split"] == "train"]
    val_rows = [r for r in rows if r["split"] == "val"]
    if not train_rows or not val_rows:
        raise SystemExit("manifest has no train or val rows: run `python -m triage.build_dataset` first")

    # Keep classes.yaml order, limited to classes that have training images.
    classes, _ = load_classes()
    present = {r["class_id"] for r in train_rows}
    class_ids = [c.id for c in classes if c.id in present]
    val_rows = [r for r in val_rows if r["class_id"] in present]

    model = timm.create_model(args.model, pretrained=not args.no_pretrained, num_classes=len(class_ids))
    cfg = model.pretrained_cfg
    mean, std = list(cfg.get("mean", (0.485, 0.456, 0.406))), list(cfg.get("std", (0.229, 0.224, 0.225)))
    model.to(device)

    train_ds = ManifestDataset(train_rows, class_ids, train_transform(mean, std))
    val_ds = ManifestDataset(val_rows, class_ids, eval_transform(mean, std))

    # Rare classes are seen more often: weight 1/sqrt(count) per image.
    counts = Counter(train_ds.targets())
    weights = [1.0 / math.sqrt(counts[t]) for t in train_ds.targets()]
    sampler = WeightedRandomSampler(weights, num_samples=len(weights), replacement=True)
    train_dl = DataLoader(train_ds, batch_size=args.batch_size, sampler=sampler,
                          num_workers=args.workers, pin_memory=device.type == "cuda", drop_last=True)
    val_dl = DataLoader(val_ds, batch_size=args.batch_size, num_workers=args.workers)

    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=args.weight_decay)
    steps_per_epoch = max(1, len(train_dl) if not args.max_steps else min(args.max_steps, len(train_dl)))
    total = args.epochs * steps_per_epoch
    warmup = steps_per_epoch
    sched = torch.optim.lr_scheduler.LambdaLR(
        opt, lambda s: (s + 1) / warmup if s < warmup else 0.5 * (1 + math.cos(math.pi * (s - warmup) / max(1, total - warmup)))
    )
    loss_fn = nn.CrossEntropyLoss(label_smoothing=args.label_smoothing)
    use_amp = device.type == "cuda"
    scaler = torch.amp.GradScaler("cuda", enabled=use_amp)

    run_dir = ROOT / "runs" / (args.run or args.model.replace("/", "_"))
    run_dir.mkdir(parents=True, exist_ok=True)
    print(f"device {device} | {len(train_ds)} train, {len(val_ds)} val | {len(class_ids)} classes | {run_dir}")

    best, history = -1.0, []
    for epoch in range(1, args.epochs + 1):
        model.train()
        t0, running, seen = time.time(), 0.0, 0
        for step, (x, y) in enumerate(train_dl):
            if args.max_steps and step >= args.max_steps:
                break
            x, y = x.to(device), y.to(device)
            with torch.autocast(device_type="cuda", enabled=use_amp):
                loss = loss_fn(model(x), y)
            opt.zero_grad(set_to_none=True)
            scaler.scale(loss).backward()
            scaler.step(opt)
            scaler.update()
            sched.step()
            running += loss.item() * len(y)
            seen += len(y)

        y_val, p_val = predict(model, val_dl, device)
        m = summary(y_val, p_val)
        history.append({"epoch": epoch, "loss": running / max(1, seen), **m})
        flag = ""
        if m["macro_f1"] > best:
            best = m["macro_f1"]
            torch.save({"model_name": args.model, "state_dict": model.state_dict(), "class_ids": class_ids,
                        "mean": mean, "std": std, "epoch": epoch, "val": m}, run_dir / "best.pt")
            flag = "  * saved"
        print(f"epoch {epoch:3} loss {history[-1]['loss']:.3f} | val acc {m['accuracy']:.3f} "
              f"macro-F1 {m['macro_f1']:.3f} ECE {m['ece']:.3f} | {time.time() - t0:.0f}s{flag}")
        (run_dir / "history.json").write_text(json.dumps(history, indent=1))

    print(f"best val macro-F1 {best:.3f} -> {run_dir / 'best.pt'}")


if __name__ == "__main__":
    main()
