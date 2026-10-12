"""
Fine-tunes Ultralytics YOLO26-seg (nano) on the NWRD rust-instance data
produced by prepare_yolo_data.py.

Default settings are smoke-test settings (few epochs, tiny CPU-friendly
batch) -- this is NOT the real training run, just enough to produce a
checkpoint to verify the eval harness against before committing to the real
Colab run on the full augmented dataset.

Usage (smoke test, on the small non-augmented yolo_data/):
    python train.py --data ./yolo_data/data.yaml --epochs 2 --name smoke_test

Usage (real run, on Colab, full augmented yolo_data_augmented/):
    python train.py --data ./yolo_data_augmented/data.yaml --epochs 100 --device 0 --name real_run
"""

import argparse

from ultralytics import YOLO


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--data", default="./yolo_data/data.yaml")
    parser.add_argument("--weights", default="yolo26n-seg.pt", help="Pretrained starting checkpoint (COCO-Seg).")
    parser.add_argument("--epochs", type=int, default=2, help="Smoke-test default: 2. Real run: 100+.")
    parser.add_argument("--imgsz", type=int, default=224, help="Matches our native patch size -- no upscaling needed.")
    parser.add_argument("--batch", type=int, default=8)
    parser.add_argument("--device", default="cpu", help="'cpu' for local smoke test, '0' for Colab GPU.")
    parser.add_argument("--project", default="./runs")
    parser.add_argument("--name", default="smoke_test")
    args = parser.parse_args()

    model = YOLO(args.weights)
    results = model.train(
        data=args.data,
        epochs=args.epochs,
        imgsz=args.imgsz,
        batch=args.batch,
        device=args.device,
        project=args.project,
        name=args.name,
        exist_ok=True,
        verbose=True,
    )
    print(f"\nTraining done. Best weights: {model.trainer.best}")


if __name__ == "__main__":
    main()
