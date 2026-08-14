import os
import sys
import time
import numpy as np
import torch
import onnxruntime as ort

# Add paths for models
sys.path.append('./crossvit')
sys.path.append('./DCFM-master')

from transformers import ViTImageProcessor, ViTForImageClassification
from models.main import DCFM

def print_table(headers, rows):
    widths = [max(len(str(x)) for x in col) for col in zip(*(rows + [headers]))]
    fmt = " | ".join(f"{{:<{w}}}" for w in widths)
    print(fmt.format(*headers))
    print("-" * (sum(widths) + 3 * (len(headers) - 1)))
    for row in rows:
        print(fmt.format(*(str(x) for x in row)))

def get_file_size_mb(path):
    if os.path.exists(path):
        return round(os.path.getsize(path) / (1024 * 1024), 2)
    return "N/A"

def cosine_similarity(a, b):
    a_flat = a.flatten()
    b_flat = b.flatten()
    denom = (np.linalg.norm(a_flat) * np.linalg.norm(b_flat))
    if denom == 0:
        return 0
    return np.dot(a_flat, b_flat) / denom

def benchmark_vit():
    print("\n================ BENCHMARKING ViT CLASSIFICATION ================")
    
    weights_path = "./crossvit/nwrdf_15.pth"
    onnx_path = "./onnx_models/vit_model.onnx"
    quant_onnx_path = "./onnx_models/vit_model_quantized.onnx"
    
    # 1. Sizes
    pt_size = get_file_size_mb(weights_path)
    onnx_size = get_file_size_mb(onnx_path)
    quant_onnx_size = get_file_size_mb(quant_onnx_path)
    
    # Create input
    dummy_input = torch.randn(8, 3, 224, 224)
    dummy_input_np = dummy_input.numpy()
    
    # 2. PyTorch Latency
    print("Loading PyTorch ViT...")
    pt_model = ViTForImageClassification.from_pretrained('google/vit-base-patch16-224')
    pt_model.classifier = torch.nn.Linear(768, 2)
    model_weights = torch.load(weights_path, map_location='cpu', weights_only=False)
    if hasattr(model_weights, 'state_dict'):
        pt_model.load_state_dict(model_weights.state_dict())
    else:
        pt_model.load_state_dict(model_weights)
    pt_model.eval()
    
    # Warmup
    with torch.no_grad():
        for _ in range(5):
            _ = pt_model(dummy_input)
            
    # Measure
    start_time = time.time()
    num_runs = 20
    with torch.no_grad():
        for _ in range(num_runs):
            pt_out = pt_model(dummy_input)
    pt_logits = pt_out.logits.numpy()
    pt_time = (time.time() - start_time) / num_runs * 1000  # ms
    
    # 3. ONNX Latency
    print("Loading ONNX ViT...")
    ort_sess = ort.InferenceSession(onnx_path, providers=['CPUExecutionProvider'])
    # Warmup
    for _ in range(5):
        _ = ort_sess.run(None, {'pixel_values': dummy_input_np})
        
    start_time = time.time()
    for _ in range(num_runs):
        onnx_out = ort_sess.run(None, {'pixel_values': dummy_input_np})
    onnx_logits = onnx_out[0]
    onnx_time = (time.time() - start_time) / num_runs * 1000  # ms
    
    # 4. Quantized ONNX Latency
    print("Loading Quantized ONNX ViT...")
    ort_quant_sess = ort.InferenceSession(quant_onnx_path, providers=['CPUExecutionProvider'])
    # Warmup
    for _ in range(5):
        _ = ort_quant_sess.run(None, {'pixel_values': dummy_input_np})
        
    start_time = time.time()
    for _ in range(num_runs):
        quant_out = ort_quant_sess.run(None, {'pixel_values': dummy_input_np})
    quant_logits = quant_out[0]
    quant_time = (time.time() - start_time) / num_runs * 1000  # ms
    
    # 5. Accuracy / Similarity
    onnx_cos = cosine_similarity(pt_logits, onnx_logits)
    quant_cos = cosine_similarity(pt_logits, quant_logits)
    onnx_mse = np.mean((pt_logits - onnx_logits) ** 2)
    quant_mse = np.mean((pt_logits - quant_logits) ** 2)
    
    # Report
    headers = ["Model Type", "File Size (MB)", "Latency (ms/batch of 8)", "Speedup", "Cosine Sim", "MSE"]
    rows = [
        ["PyTorch (FP32)", pt_size, f"{pt_time:.2f} ms", "1.0x (Base)", "1.0000", "0.0"],
        ["ONNX (FP32)", onnx_size, f"{onnx_time:.2f} ms", f"{pt_time/onnx_time:.2f}x", f"{onnx_cos:.6f}", f"{onnx_mse:.6e}"],
        ["ONNX Quant (INT8)", quant_onnx_size, f"{quant_time:.2f} ms", f"{pt_time/quant_time:.2f}x", f"{quant_cos:.6f}", f"{quant_mse:.6e}"]
    ]
    print_table(headers, rows)


def benchmark_dcfm():
    print("\n================ BENCHMARKING DCFM SEGMENTATION ================")
    
    weights_path = "./DCFM-master/best_ep12_Smeasure0.7256.pth"
    onnx_dyn_path = "./onnx_models/dcfm_model_dynamic.onnx"
    onnx_quant_dyn_path = "./onnx_models/dcfm_model_dynamic_quantized.onnx"
    onnx_fix_path = "./onnx_models/dcfm_model_fixed12.onnx"
    onnx_quant_fix_path = "./onnx_models/dcfm_model_fixed12_dyn_quantized.onnx"
    
    # Sizes
    pt_size = get_file_size_mb(weights_path)
    onnx_dyn_size = get_file_size_mb(onnx_dyn_path)
    quant_dyn_size = get_file_size_mb(onnx_quant_dyn_path)
    onnx_fix_size = get_file_size_mb(onnx_fix_path)
    quant_fix_size = get_file_size_mb(onnx_quant_fix_path)
    
    # Create input: DCFM runs with batch_size=12 for groups of patches
    batch_size = 12
    dummy_x = torch.randn(batch_size, 3, 224, 224)
    dummy_gt = torch.zeros(batch_size, 1, 224, 224)
    dummy_x_np = dummy_x.numpy()
    dummy_gt_np = dummy_gt.numpy()
    
    # 1. PyTorch Latency
    print("Loading PyTorch DCFM...")
    pt_model = DCFM()
    dcfm_dict = torch.load(weights_path, map_location='cpu')
    pt_model.dcfmnet.load_state_dict(dcfm_dict)
    pt_model.eval()
    pt_model.set_mode('test')
    
    # Warmup
    for _ in range(3):
        _ = pt_model(dummy_x, dummy_gt)
        
    start_time = time.time()
    num_runs = 10
    for _ in range(num_runs):
        pt_out = pt_model(dummy_x, dummy_gt)
    pt_out_np = pt_out[-1].numpy()  # Use last prediction output
    pt_time = (time.time() - start_time) / num_runs * 1000  # ms
    
    # Helper benchmark function for ONNX Sessions
    def run_ort_benchmark(model_path, name):
        if not os.path.exists(model_path):
            print(f"Skipping {name} (file not found)")
            return None, None
        print(f"Loading {name}...")
        sess = ort.InferenceSession(model_path, providers=['CPUExecutionProvider'])
        
        # Build input feed dynamically based on session expectations
        expected_inputs = [i.name for i in sess.get_inputs()]
        input_feed = {}
        if 'x' in expected_inputs:
            input_feed['x'] = dummy_x_np
        if 'gt' in expected_inputs:
            input_feed['gt'] = dummy_gt_np
            
        # Warmup
        for _ in range(3):
            _ = sess.run(None, input_feed)
            
        start = time.time()
        for _ in range(num_runs):
            out = sess.run(None, input_feed)
        avg_time = (time.time() - start) / num_runs * 1000
        out_np = out[-1]  # Get last output
        return avg_time, out_np

    # 2. ONNX FP32 Dynamic
    time_onnx_dyn, out_onnx_dyn = run_ort_benchmark(onnx_dyn_path, "ONNX Dynamic FP32")
    
    # 3. ONNX Quant Dynamic
    time_quant_dyn, out_quant_dyn = run_ort_benchmark(onnx_quant_dyn_path, "ONNX Dynamic Quantized INT8")
    
    # Similarity Metrics
    def get_metrics(out_np):
        if out_np is None:
            return "N/A", "N/A"
        cos = cosine_similarity(pt_out_np, out_np)
        mse = np.mean((pt_out_np - out_np) ** 2)
        return f"{cos:.6f}", f"{mse:.6e}"

    headers = ["Model Type", "File Size (MB)", "Latency (ms/batch of 12)", "Speedup", "Cosine Sim", "MSE"]
    
    rows = [
        ["PyTorch (FP32)", pt_size, f"{pt_time:.2f} ms", "1.0x (Base)", "1.0000", "0.0"],
    ]
    
    if time_onnx_dyn is not None:
        cos, mse = get_metrics(out_onnx_dyn)
        rows.append(["ONNX Dyn (FP32)", onnx_dyn_size, f"{time_onnx_dyn:.2f} ms", f"{pt_time/time_onnx_dyn:.2f}x", cos, mse])
    if time_quant_dyn is not None:
        cos, mse = get_metrics(out_quant_dyn)
        rows.append(["ONNX Dyn Quant (INT8)", quant_dyn_size, f"{time_quant_dyn:.2f} ms", f"{pt_time/time_quant_dyn:.2f}x", cos, mse])
        
    print_table(headers, rows)


if __name__ == '__main__':
    benchmark_vit()
    benchmark_dcfm()
