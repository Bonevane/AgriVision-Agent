"""Export a run as the files the app loads (the deliverable contract).

    python -m triage.export --run mobilenetv3_large_100              # dynamic INT8 (app default)
    python -m triage.export --run mobilenetv3_large_100 --quant static
    python -m triage.export --dummy                                  # untrained stand-in for app work

Writes exports/<run>/:
    triage.onnx              INT8 model. Input "pixel_values" [N,3,224,224] float32, output "logits" [N,C]
    triage_fp32.onnx         same model before quantisation (for debugging only, not shipped)
    triage_preprocess.json   resize, mean, std, retake threshold
    labels.json              index -> class id, crop, condition, English / Urdu name, route
    advice.json              short advice per class (keeps any text already written)
    RESULTS.md               copied from the run, if evaluated

Dynamic QUInt8 matches the app's other models (QInt8 weights crashed onnxruntime-mobile on
Android, see lightweight-models/classification/quantize_onnx.py). Static QDQ is usually more
accurate for CNNs but is untested in the app; compare both with the parity numbers printed here.
"""

from __future__ import annotations

import argparse
import json
import random
import shutil

import numpy as np
import onnxruntime as ort
import timm
import torch
from onnxruntime.quantization import CalibrationDataReader, QuantFormat, QuantType, quantize_dynamic, quantize_static
from PIL import Image, ImageOps

from .config import ROOT, load_classes
from .data import SIZE, eval_transform, load_checkpoint, read_manifest

IMAGENET_MEAN, IMAGENET_STD = [0.485, 0.456, 0.406], [0.229, 0.224, 0.225]


def sample_inputs(class_ids, mean, std, split: str, n: int) -> list[np.ndarray]:
    """Up to n preprocessed images from the manifest; random tensors if there are none."""
    tf = eval_transform(mean, std)
    try:
        rows = [r for r in read_manifest() if r["split"] == split and r["class_id"] in class_ids]
    except FileNotFoundError:
        rows = []
    random.Random(0).shuffle(rows)
    out = []
    for r in rows[:n]:
        with Image.open(ROOT / r["path"]) as im:
            out.append(tf(ImageOps.exif_transpose(im).convert("RGB")).unsqueeze(0).numpy())
    if not out:
        g = torch.Generator().manual_seed(0)
        out = [torch.randn(1, 3, SIZE, SIZE, generator=g).numpy() for _ in range(n)]
    return out


class Reader(CalibrationDataReader):
    def __init__(self, inputs):
        self.it = iter([{"pixel_values": x} for x in inputs])

    def get_next(self):
        return next(self.it, None)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", help="run name under runs/")
    ap.add_argument("--dummy", action="store_true", help="export an untrained model over all classes")
    ap.add_argument("--quant", choices=["dynamic", "static"], default="dynamic")
    ap.add_argument("--parity-images", type=int, default=200)
    args = ap.parse_args()
    if not args.run and not args.dummy:
        raise SystemExit("give --run <name> or --dummy")

    classes, _ = load_classes()
    by_id = {c.id: c for c in classes}
    if args.dummy:
        name = "dummy"
        class_ids = [c.id for c in classes]
        model = timm.create_model("mobilenetv3_small_050", pretrained=False, num_classes=len(class_ids)).eval()
        mean, std, threshold = IMAGENET_MEAN, IMAGENET_STD, 0.5
        model_name = "mobilenetv3_small_050 (untrained)"
    else:
        name = args.run
        model, ck = load_checkpoint(ROOT / "runs" / name / "best.pt")
        class_ids, mean, std, model_name = ck["class_ids"], ck["mean"], ck["std"], ck["model_name"]
        eval_file = ROOT / "runs" / name / "eval.json"
        if not eval_file.exists():
            raise SystemExit(f"run `python -m triage.evaluate --run {name}` first (it picks the retake threshold)")
        threshold = json.loads(eval_file.read_text())["threshold"]

    out = ROOT / "exports" / name
    out.mkdir(parents=True, exist_ok=True)
    fp32, int8 = out / "triage_fp32.onnx", out / "triage.onnx"

    torch.onnx.export(
        model, torch.randn(1, 3, SIZE, SIZE), str(fp32), export_params=True, opset_version=14,
        do_constant_folding=True, input_names=["pixel_values"], output_names=["logits"],
        dynamic_axes={"pixel_values": {0: "batch_size"}, "logits": {0: "batch_size"}},
    )
    if args.quant == "dynamic":
        quantize_dynamic(str(fp32), str(int8), weight_type=QuantType.QUInt8)
    else:
        calib = sample_inputs(class_ids, mean, std, "train", 200)
        quantize_static(str(fp32), str(int8), Reader(calib), quant_format=QuantFormat.QDQ,
                        activation_type=QuantType.QUInt8, weight_type=QuantType.QInt8, per_channel=True)

    # Parity: PyTorch FP32 vs ONNX FP32 vs ONNX INT8, on held-out images.
    inputs = sample_inputs(class_ids, mean, std, "test", args.parity_images)
    s32 = ort.InferenceSession(str(fp32), providers=["CPUExecutionProvider"])
    s8 = ort.InferenceSession(str(int8), providers=["CPUExecutionProvider"])
    max_diff, agree = 0.0, 0
    with torch.no_grad():
        for x in inputs:
            ref = model(torch.from_numpy(x)).numpy()
            o32 = s32.run(None, {"pixel_values": x})[0]
            o8 = s8.run(None, {"pixel_values": x})[0]
            max_diff = max(max_diff, float(np.abs(ref - o32).max()))
            agree += int(o8.argmax() == ref.argmax())
    parity = {"images": len(inputs), "fp32_onnx_max_abs_diff": max_diff, "int8_top1_agreement": agree / len(inputs)}

    (out / "triage_preprocess.json").write_text(json.dumps({
        "input_name": "pixel_values", "output_name": "logits", "layout": "NCHW", "dtype": "float32",
        "width": SIZE, "height": SIZE, "resize": "bilinear, whole image, no crop, aspect not kept",
        "scale": "divide by 255", "mean": mean, "std": std, "color": "RGB",
        "retake_threshold": threshold, "model": model_name, "quantization": args.quant,
        "dummy": args.dummy, "parity": parity,
    }, indent=1, ensure_ascii=False), encoding="utf-8")

    labels = []
    for i, cid in enumerate(class_ids):
        c = by_id[cid]
        labels.append({"index": i, "id": cid, "crop": c.crop, "condition": cid.split("__", 1)[1],
                       "en": c.en, "ur": c.ur, "route": c.route})
    (out / "labels.json").write_text(json.dumps(labels, indent=1, ensure_ascii=False), encoding="utf-8")

    # advice.json: keep text someone already wrote (in exports/advice.json, shared by all runs).
    shared = ROOT / "exports" / "advice.json"
    advice = json.loads(shared.read_text(encoding="utf-8")) if shared.exists() else {}
    for cid in class_ids:
        if by_id[cid].route == "advice_card":
            advice.setdefault(cid, {"en": "", "ur": "", "checked_by": ""})
    shared.write_text(json.dumps(advice, indent=1, ensure_ascii=False), encoding="utf-8")
    shutil.copy(shared, out / "advice.json")

    if not args.dummy and (ROOT / "runs" / name / "RESULTS.md").exists():
        shutil.copy(ROOT / "runs" / name / "RESULTS.md", out / "RESULTS.md")

    print(f"exported {len(class_ids)} classes -> {out}")
    print(f"  triage.onnx {int8.stat().st_size / 1e6:.1f} MB (fp32 {fp32.stat().st_size / 1e6:.1f} MB)")
    print(f"  parity on {parity['images']} images: ONNX fp32 max diff {max_diff:.2e}, "
          f"INT8 top-1 agreement {parity['int8_top1_agreement']:.1%}")
    if parity["int8_top1_agreement"] < 0.98 and not args.dummy:
        print("  WARNING: INT8 changes more than 2% of answers; try --quant static or keep fp32")


if __name__ == "__main__":
    main()
