"""
Re-quantizes ViT and DCFM to dynamic INT8 with UNSIGNED (QUInt8) weights
instead of the QInt8 weights quantize_onnx.py uses.

Why: ConvInteger's CPU kernel historically only implements the uint8(activation)
x uint8(weight) type combination. Dynamic quantization's activations are always
uint8, so QInt8 weights produce an unsupported uint8xint8 ConvInteger node -
this is exactly what crashed on Android's onnxruntime mobile build with
ORT_NOT_IMPLEMENTED for '/vit/embeddings/patch_embeddings/projection/Conv_quant'.
(Fixed upstream for int8 weights in https://github.com/microsoft/onnxruntime/pull/26585,
merged 2025-11-24, but not yet in the ORT version mobile runtimes bundle.)
QUInt8 weights keep everything in the uint8xuint8 combination that's always
been supported, at the same INT8 size/speed benefit.

Outputs are suffixed _mobile.onnx so they don't overwrite the existing
QInt8-quantized files.
"""
import argparse
import os
from onnxruntime.quantization import quantize_dynamic, QuantType


def quantize_uint8(input_model, output_model, label):
    print(f"\n--- Quantizing {label} (Dynamic, QUInt8 weights) ---")
    print(f"Input: {input_model}")
    print(f"Output: {output_model}")
    quantize_dynamic(
        model_input=input_model,
        model_output=output_model,
        weight_type=QuantType.QUInt8,
    )
    print(f"{label} mobile-compatible dynamic quantization completed!")


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument("--vit-only", action="store_true", help="Skip the DCFM quantization (DCFM isn't changing).")
    parser.add_argument("--vit-input", default="./onnx_models/vit_model.onnx")
    parser.add_argument("--vit-output", default="./onnx_models/vit_model_quantized_mobile.onnx")
    args = parser.parse_args()

    onnx_dir = "./onnx_models"

    vit_in = args.vit_input
    vit_out = args.vit_output

    dcfm_in = os.path.join(onnx_dir, "dcfm_model_dynamic.onnx")
    dcfm_out = os.path.join(onnx_dir, "dcfm_model_dynamic_quantized_mobile.onnx")

    if os.path.exists(vit_in):
        quantize_uint8(vit_in, vit_out, "ViT")
    else:
        print(f"ViT ONNX model not found at {vit_in}")

    if not args.vit_only:
        if os.path.exists(dcfm_in):
            quantize_uint8(dcfm_in, dcfm_out, "DCFM")
        else:
            print(f"DCFM ONNX model not found at {dcfm_in}")
