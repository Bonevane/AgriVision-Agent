"""
Exports a DeepLabV3+ checkpoint to ONNX. Same conventions as the other
candidates' export scripts: opset 14, do_constant_folding=True, dynamic
batch axis.

Usage:
    python export_onnx.py --weights best_deeplab_12.pth --encoder resnet50 --output deeplabv3plus.onnx
"""

import argparse

import segmentation_models_pytorch as smp
import torch


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--weights", default="best_deeplab_12.pth")
    parser.add_argument("--encoder", default="resnet50")
    parser.add_argument("--output", default="deeplabv3plus.onnx")
    args = parser.parse_args()

    print(f"Loading DeepLabV3+ weights from {args.weights}...")
    loaded = torch.load(args.weights, map_location="cpu")
    encoder = args.encoder
    if isinstance(loaded, dict) and "encoder" in loaded:
        encoder = loaded["encoder"]
    model = smp.DeepLabV3Plus(encoder_name=encoder, encoder_weights=None, in_channels=3, classes=1, activation=None)
    if isinstance(loaded, dict) and "model_state_dict" in loaded:
        model.load_state_dict(loaded["model_state_dict"])
    else:
        model.load_state_dict(loaded)
    model.eval()

    dummy_input = torch.randn(1, 3, 224, 224)

    print(f"Exporting to {args.output} (encoder={encoder})...")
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
    print("DeepLabV3+ exported successfully!")


if __name__ == "__main__":
    main()
