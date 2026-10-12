"""
Exports a PIDNet-S checkpoint to ONNX. Conventions matched to
segmentation-baseline/export_onnx.py / ../pdsnets/export_onnx.py: opset 14,
do_constant_folding=True, dynamic batch axis.

Exports the RAW model output (1/8 input resolution, e.g. 28x28 for a
224x224 input) -- matches eval_pidnet.py's ONNX path, which does the
upsample-back-to-224x224 step itself after running the session, same as
the PyTorch path does.

Usage:
    python export_onnx.py --weights best_pidnet_5.pth --output pidnet.onnx
"""

import argparse

import torch

from pidnet import PIDNet


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--weights", default="best_pidnet_5.pth")
    parser.add_argument("--output", default="pidnet.onnx")
    args = parser.parse_args()

    print(f"Loading PIDNet-S weights from {args.weights}...")
    model = PIDNet(m=2, n=3, num_classes=1, planes=32, ppm_planes=96, head_planes=128, augment=False)
    loaded = torch.load(args.weights, map_location="cpu")
    if isinstance(loaded, dict) and "model_state_dict" in loaded:
        model.load_state_dict(loaded["model_state_dict"])
    else:
        model.load_state_dict(loaded)
    model.eval()

    dummy_input = torch.randn(1, 3, 224, 224)

    print(f"Exporting to {args.output}...")
    torch.onnx.export(
        model,
        dummy_input,
        args.output,
        export_params=True,
        opset_version=14,
        do_constant_folding=True,
        input_names=["pixel_values"],
        output_names=["mask_logits"],
        dynamic_axes={"pixel_values": {0: "batch_size"}, "mask_logits": {0: "batch_size"}},
    )
    print("PIDNet-S exported successfully!")


if __name__ == "__main__":
    main()
