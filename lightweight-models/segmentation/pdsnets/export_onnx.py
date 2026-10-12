"""
Exports the PDSNets (LinkNet+ResNet18) checkpoint to ONNX.

Conventions matched to segmentation-baseline/export_onnx.py for consistency
with how ViT/DCFM were exported: opset 14, do_constant_folding=True, dynamic
batch axis.

Usage:
    python export_onnx.py --weights best_pdsnets_7.pth --output pdsnets.onnx
"""

import argparse

import segmentation_models_pytorch as smp
import torch


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--weights", default="best_pdsnets_7.pth")
    parser.add_argument("--output", default="pdsnets.onnx")
    args = parser.parse_args()

    print(f"Loading PDSNets weights from {args.weights}...")
    model = smp.Linknet(encoder_name="resnet18", encoder_weights=None, in_channels=3, classes=1, activation=None)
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
    print("PDSNets exported successfully!")


if __name__ == "__main__":
    main()
