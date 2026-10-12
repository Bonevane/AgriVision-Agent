"""
Optional drop-in replacement for server_onnx.py's classify_patches_with_vit,
used by the 4 DCFM-replacement eval scripts (eval_pdsnets.py, eval_pidnet.py,
eval_deeplabv3plus.py, eval_yolo26seg.py) to swap the Table 4 pipeline's
classify step from the default ViT-base to a lightweight timm classifier
candidate (e.g. a quantized EfficientViT ONNX export), while leaving the
rest of the verified Table 4 protocol (patch grid, GT threshold, segmenter
call, pooled pixel metrics) untouched.

Same softmax/argmax inference logic as eval_classifier.py's classify_patch,
factored out so it can be shared instead of duplicated across 4 files.
"""

import numpy as np
import onnxruntime as ort
import timm
from torchvision import transforms as torchvision_transforms


def _softmax(logits: np.ndarray) -> np.ndarray:
    e = np.exp(logits - logits.max())
    return e / e.sum()


def load_onnx_classifier(onnx_path: str, timm_model_name: str):
    """Returns (session, transform) -- transform resolved from the timm
    model's own pretrained config, same as eval_classifier.py.

    Matches classification/train.py's build_model_and_transforms() (post
    resize/crop fix, Aug 2026): direct resize to the model's own target
    size, own mean/std, no separate crop step -- NOT timm's own
    is_training=False transform, which resizes up past the target size then
    center-crops back down. See eval_classifier.py's matching comment for
    why that crop step is wrong for patches already at the model's input
    size. Scoring a fix-retrained checkpoint with the old crop transform
    here would silently reintroduce the same train/eval mismatch."""
    ref_model = timm.create_model(timm_model_name, pretrained=False, num_classes=2)
    data_config = timm.data.resolve_data_config({}, model=ref_model)
    del ref_model
    target_size = data_config["input_size"][-1]  # square H==W for all 8 candidates
    transform = torchvision_transforms.Compose([
        torchvision_transforms.Resize((target_size, target_size), interpolation=torchvision_transforms.InterpolationMode.BICUBIC),
        torchvision_transforms.ToTensor(),
        torchvision_transforms.Normalize(mean=data_config["mean"], std=data_config["std"]),
    ])
    session = ort.InferenceSession(str(onnx_path), providers=["CPUExecutionProvider"])
    return session, transform


def classify_patches_onnx(patches, session, transform, confidence_threshold: float = 0.5):
    """Same interface/semantics as backend.classify_patches_with_vit:
    returns (rust_indices, predictions) over the given patch list."""
    rust_indices = []
    predictions = []
    for i, patch in enumerate(patches):
        x = transform(patch).unsqueeze(0).numpy()
        logits = session.run(None, {"pixel_values": x})[0][0]
        probs = _softmax(logits)
        is_rust = bool(probs[1] >= confidence_threshold)
        predictions.append(is_rust)
        if is_rust:
            rust_indices.append(i)
    return rust_indices, predictions
