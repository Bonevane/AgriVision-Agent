"""
Dynamic INT8 quantization of a lightweight classifier's ONNX export.

Uses QUInt8 (not the default QInt8), matching
segmentation-baseline/quantize_onnx_mobile.py's established convention -- QInt8
weights produce an unsupported uint8xint8 ConvInteger combination that
crashed on Android's onnxruntime mobile build for the ViT model; QUInt8
avoids that at the same size/speed benefit. Applying the same fix
preemptively here rather than rediscovering it.

Usage:
    python quantize_onnx.py --input efficientvit_b0.onnx --output efficientvit_b0_quantized.onnx
"""

import argparse

from onnxruntime.quantization import quantize_dynamic, QuantType


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()

    print(f"Quantizing {args.input} -> {args.output} (Dynamic, QUInt8 weights)")
    quantize_dynamic(
        model_input=args.input,
        model_output=args.output,
        weight_type=QuantType.QUInt8,
    )
    print("Done.")


if __name__ == "__main__":
    main()
