"""
Exports a fine-tuned lightweight classifier checkpoint to ONNX.

Conventions matched to the rest of this project's export scripts
(segmentation-baseline/export_onnx.py, segmentation/*/export_onnx.py):
opset 14, do_constant_folding=True, dynamic batch axis.

Usage:
    python export_onnx.py --timm-model efficientvit_b0.r224_in1k \
        --weights checkpoints_efficientvit_b0/best.pth --output efficientvit_b0.onnx
"""

import argparse

import timm
import torch


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--timm-model", required=True)
    parser.add_argument("--weights", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()

    print(f"Loading {args.timm_model} weights from {args.weights}...")
    model = timm.create_model(args.timm_model, pretrained=False, num_classes=2)
    loaded = torch.load(args.weights, map_location="cpu")
    if isinstance(loaded, dict) and "model_state_dict" in loaded:
        model.load_state_dict(loaded["model_state_dict"])
    else:
        model.load_state_dict(loaded)
    model.eval()

    data_config = timm.data.resolve_data_config({}, model=model)
    input_size = data_config["input_size"]  # (3, H, W) -- not all 5 candidates use 224
    dummy_input = torch.randn(1, *input_size)
    print(f"Input size resolved from model config: {input_size}")

    print(f"Exporting to {args.output}...")
    torch.onnx.export(
        model,
        dummy_input,
        args.output,
        export_params=True,
        opset_version=14,
        do_constant_folding=True,
        input_names=["pixel_values"],
        output_names=["logits"],
        dynamic_axes={"pixel_values": {0: "batch_size"}, "logits": {0: "batch_size"}},
    )
    print(f"{args.timm_model} exported successfully!")


if __name__ == "__main__":
    main()
