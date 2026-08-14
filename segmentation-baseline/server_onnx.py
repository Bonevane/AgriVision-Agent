from fastapi import FastAPI, File, Form, UploadFile, HTTPException
from fastapi.responses import Response
import numpy as np
import os
from PIL import Image
import io
import base64
import json
from typing import Optional, List
import uvicorn
import argparse
import sys
import cv2
from pathlib import Path
from contextlib import asynccontextmanager
import math
import hashlib

# Caching helpers for classification
CACHE_DIR = Path(".cache")
CACHE_FILE = CACHE_DIR / "last_classification.json"

def save_classification_cache(image_hash: str, rust_indices: list, predictions: list, patch_size: int, overlap: int, max_dim: int, confidence_threshold: float):
    try:
        CACHE_DIR.mkdir(exist_ok=True)
        cache_data = {
            "image_hash": image_hash,
            "rust_indices": rust_indices,
            "predictions": predictions,
            "patch_size": patch_size,
            "overlap": overlap,
            "max_dim": max_dim,
            "confidence_threshold": confidence_threshold
        }
        with open(CACHE_FILE, "w") as f:
            json.dump(cache_data, f)
        print(f"Classification cache saved for image hash: {image_hash}")
    except Exception as e:
        print(f"Failed to save classification cache: {e}")

def load_classification_cache(image_hash: str, patch_size: int, overlap: int, max_dim: int, confidence_threshold: float):
    try:
        if not CACHE_FILE.exists():
            return None
        with open(CACHE_FILE, "r") as f:
            cache_data = json.load(f)
        
        if (cache_data.get("image_hash") == image_hash and
            cache_data.get("patch_size") == patch_size and
            cache_data.get("overlap") == overlap and
            cache_data.get("max_dim") == max_dim and
            cache_data.get("confidence_threshold") == confidence_threshold):
            print(f"Classification cache hit for image hash: {image_hash}")
            return cache_data.get("rust_indices"), cache_data.get("predictions")
    except Exception as e:
        print(f"Failed to load classification cache: {e}")
    return None

import time

def get_memory_usage_mb() -> float:
    try:
        import psutil
        process = psutil.Process(os.getpid())
        return process.memory_info().rss / (1024 * 1024)
    except ImportError:
        try:
            import ctypes
            from ctypes import wintypes
            
            class PROCESS_MEMORY_COUNTERS(ctypes.Structure):
                _fields_ = [
                    ("cb", wintypes.DWORD),
                    ("PageFaultCount", wintypes.DWORD),
                    ("PeakWorkingSetSize", ctypes.c_size_t),
                    ("WorkingSetSize", ctypes.c_size_t),
                    ("QuotaPeakPagedPoolUsage", ctypes.c_size_t),
                    ("QuotaPagedPoolUsage", ctypes.c_size_t),
                    ("QuotaPeakNonPagedPoolUsage", ctypes.c_size_t),
                    ("QuotaNonPagedPoolUsage", ctypes.c_size_t),
                    ("PagefileUsage", ctypes.c_size_t),
                    ("PeakPagefileUsage", ctypes.c_size_t),
                ]
            
            GetProcessMemoryInfo = ctypes.windll.psapi.GetProcessMemoryInfo
            GetCurrentProcess = ctypes.windll.kernel32.GetCurrentProcess
            
            counters = PROCESS_MEMORY_COUNTERS()
            counters.cb = ctypes.sizeof(PROCESS_MEMORY_COUNTERS)
            if GetProcessMemoryInfo(GetCurrentProcess(), ctypes.byref(counters), counters.cb):
                return counters.WorkingSetSize / (1024 * 1024)
        except Exception:
            pass
    return 0.0

# Add paths for our models
sys.path.append('./crossvit')
sys.path.append('./DCFM-master')

# Placeholder variables for optional libraries (imported dynamically inside paths)
DCFM = None
ViTImageProcessor = None
ViTForImageClassification = None

# Global model variables
vit_model = None  # PyTorch model or ONNX InferenceSession
vit_processor = None
dcfm_model = None  # PyTorch model or ONNX InferenceSession
device = None
use_onnx = False


def resize_image_max_dim(image: Image.Image, max_dim: int) -> Image.Image:
    """
    Resize PIL image maintaining aspect ratio if its max dimension exceeds max_dim.
    """
    if max_dim <= 0:
        return image
    
    width, height = image.size
    current_max = max(width, height)
    if current_max <= max_dim:
        return image
        
    scale = max_dim / current_max
    new_width = int(width * scale)
    new_height = int(height * scale)
    
    print(f"Downscaling image from {width}x{height} to {new_width}x{new_height} (max dimension: {max_dim})")
    return image.resize((new_width, new_height), Image.LANCZOS)


def create_patches(image, patch_size=224, overlap=32):
    """
    Create overlapping patches from a large image for ViT classification
    """
    width, height = image.size
    step_size = patch_size - overlap
    
    cols = math.ceil((width - overlap) / step_size)
    rows = math.ceil((height - overlap) / step_size)
    
    patches = []
    patch_info = []
    
    for row in range(rows):
        for col in range(cols):
            x = col * step_size
            y = row * step_size
            
            x = min(x, width - patch_size)
            y = min(y, height - patch_size)
            
            patch = image.crop((x, y, x + patch_size, y + patch_size))
            patches.append(patch)
            patch_info.append((x, y, patch_size, patch_size))
    
    return patches, patch_info, (rows, cols, step_size)


def classify_patches_with_vit(patches, confidence_threshold=0.5):
    """
    Classify patches using ViT model (PyTorch or ONNX) into rust/non-rust
    """
    global vit_model, vit_processor, device, use_onnx
    
    if vit_model is None or vit_processor is None:
        print("Warning: ViT model or processor not loaded. Treating all patches as rust.")
        return list(range(len(patches))), [1.0] * len(patches)
    
    if len(patches) == 0:
        return [], []
    
    if use_onnx:
        try:
            rust_indices = []
            predictions = []
            batch_size = 8
            
            for i in range(0, len(patches), batch_size):
                batch_patches = patches[i:i + batch_size]
                batch_images = []
                for patch in batch_patches:
                    patch_rgb = patch.convert('RGB')
                    if patch_rgb.size != (224, 224):
                        patch_rgb = patch_rgb.resize((224, 224), Image.LANCZOS)
                    batch_images.append(patch_rgb)
                
                # Same do_rescale fix as the PyTorch path below -- see its comment.
                inputs = vit_processor(images=batch_images, return_tensors="np")
                pixel_values = inputs['pixel_values']
                
                outputs = vit_model.run(None, {'pixel_values': pixel_values})
                logits = outputs[0]
                
                # Softmax in numpy for rust class probabilities
                exp_logits = np.exp(logits - np.max(logits, axis=1, keepdims=True))
                probs = exp_logits / np.sum(exp_logits, axis=1, keepdims=True)
                rust_probs = probs[:, 1]
                
                for j, prob in enumerate(rust_probs):
                    global_idx = i + j
                    prob_value = float(prob)
                    predictions.append(prob_value)
                    
                    if prob_value >= confidence_threshold:
                        rust_indices.append(global_idx)
                        
            print(f"ONNX ViT classified {len(rust_indices)} patches as rust out of {len(patches)} total patches")
            return rust_indices, predictions
            
        except Exception as e:
            print(f"Error in ONNX ViT classification: {e}")
            return list(range(len(patches))), [1.0] * len(patches)
    else:
        # PyTorch path
        import torch
        try:
            vit_model.eval()
            rust_indices = []
            predictions = []
            
            with torch.no_grad():
                batch_size = 8
                for i in range(0, len(patches), batch_size):
                    batch_patches = patches[i:i + batch_size]
                    batch_images = []
                    for patch in batch_patches:
                        patch_rgb = patch.convert('RGB')
                        if patch_rgb.size != (224, 224):
                            patch_rgb = patch_rgb.resize((224, 224), Image.LANCZOS)
                        batch_images.append(patch_rgb)
                    
                    # do_rescale must NOT be False here. batch_images are raw PIL
                    # images with pixel values in [0, 255]; do_rescale=False tells
                    # the processor to skip the /255 rescale step, assuming the caller
                    # already normalized to [0, 1] (as crossvit/test.py does via
                    # transforms.ToTensor() before calling the processor). Without that
                    # prior rescale, this produced pixel values up to ~507 (mean ~253)
                    # instead of the correct [-1, 1] range, badly degrading the model.
                    inputs = vit_processor(images=batch_images, return_tensors="pt")
                    inputs = {k: v.to(device) for k, v in inputs.items()}

                    outputs = vit_model(**inputs)
                    logits = outputs.logits

                    probs = torch.softmax(logits, dim=1)
                    rust_probs = probs[:, 1]
                    
                    for j, prob in enumerate(rust_probs):
                        global_idx = i + j
                        prob_value = prob.item()
                        predictions.append(prob_value)
                        
                        if prob_value >= confidence_threshold:
                            rust_indices.append(global_idx)
                            
                    del inputs, outputs, logits, probs, rust_probs
                    if device.type == 'cuda':
                        torch.cuda.empty_cache()
            
            print(f"PyTorch ViT classified {len(rust_indices)} patches as rust out of {len(patches)} total patches")
            return rust_indices, predictions
            
        except Exception as e:
            print(f"Error in PyTorch ViT classification: {e}")
            return list(range(len(patches))), [1.0] * len(patches)


def group_rust_patches(rust_patches, max_group_size=12):
    """
    Group rust patches for co-saliency detection
    """
    groups = []
    for i in range(0, len(rust_patches), max_group_size):
        group = rust_patches[i:i + max_group_size]
        if len(group) > 0:
            groups.append(group)
    return groups


def preprocess_patches_for_dcfm(patches):
    """
    Preprocess patches for DCFM input
    """
    global use_onnx
    if not patches:
        return None
        
    img_size = 224
    batch_size = len(patches)
    
    if use_onnx:
        # Pure NumPy preprocessing to avoid importing torch/torchvision in ONNX mode
        mean = np.array([0.485, 0.456, 0.406], dtype=np.float32).reshape(3, 1, 1)
        std = np.array([0.229, 0.224, 0.225], dtype=np.float32).reshape(3, 1, 1)
        
        imgs = np.zeros((batch_size, 3, img_size, img_size), dtype=np.float32)
        gts = np.zeros((batch_size, 1, img_size, img_size), dtype=np.float32)
        
        for idx, patch in enumerate(patches):
            # Resize
            img_resized = patch.convert('RGB').resize((img_size, img_size), Image.BILINEAR)
            gt_resized = patch.convert('L').resize((img_size, img_size), Image.NEAREST)
            
            # ToTensor + Normalize for RGB image
            img_arr = np.array(img_resized, dtype=np.float32) / 255.0
            img_arr = img_arr.transpose(2, 0, 1)  # HWC to CHW
            img_arr = (img_arr - mean) / std
            
            # ToTensor for Grayscale GT image
            gt_arr = np.array(gt_resized, dtype=np.float32) / 255.0
            gt_arr = np.expand_dims(gt_arr, axis=0)  # HW to 1HW
            
            imgs[idx] = img_arr
            gts[idx] = gt_arr
            
        return imgs, gts
    else:
        # PyTorch path
        import torch
        from dataset import FixedResize, Compose, ToTensor, Normalize
        
        transform = Compose([
            FixedResize(img_size),
            ToTensor(),
            Normalize(mean=[0.485, 0.456, 0.406], std=[0.229, 0.224, 0.225])
        ])
        
        imgs = torch.zeros(batch_size, 3, img_size, img_size)
        gts = torch.zeros(batch_size, 1, img_size, img_size)
        
        for idx, patch in enumerate(patches):
            patch = patch.convert('RGB')
            gt = patch.convert('L')
            img_tensor, gt_tensor = transform(patch, gt)
            imgs[idx] = img_tensor
            gts[idx] = gt_tensor
        
        return imgs, gts


def run_dcfm_on_groups(patch_groups):
    """
    Run DCFM co-saliency detection on groups of rust patches (PyTorch or ONNX)
    """
    global dcfm_model, device, use_onnx
    
    if dcfm_model is None:
        print("Warning: DCFM model not loaded. Returning dummy segmentations.")
        all_results = []
        for group in patch_groups:
            for _ in group:
                dummy_mask = np.ones((224, 224), dtype=np.float32)
                all_results.append(dummy_mask)
        return all_results
    
    all_results = []
    
    if use_onnx:
        for group in patch_groups:
            if len(group) == 0:
                continue
                
            imgs_np, gts_np = preprocess_patches_for_dcfm(group)
            if imgs_np is None:
                continue
            
            try:
                # Dynamic inputs: gt may be optimized away
                expected_inputs = [inp.name for inp in dcfm_model.get_inputs()]
                input_feed = {}
                if 'x' in expected_inputs:
                    input_feed['x'] = imgs_np
                if 'gt' in expected_inputs:
                    input_feed['gt'] = gts_np
                    
                outputs = dcfm_model.run(None, input_feed)
                final_preds = outputs[-1]  # Get last prediction
                
                # Apply sigmoid in numpy with clipping to prevent overflow
                final_preds = 1.0 / (1.0 + np.exp(-np.clip(final_preds, -88, 88)))
                
                for i in range(final_preds.shape[0]):
                    mask = final_preds[i, 0, :, :]
                    all_results.append(mask)
                    
            except Exception as e:
                print(f"Error in ONNX DCFM inference: {e}")
                for _ in group:
                    dummy_mask = np.ones((224, 224), dtype=np.float32)
                    all_results.append(dummy_mask)
        return all_results
    else:
        # PyTorch path
        import torch
        dcfm_model.eval()
        dcfm_model.set_mode('test')
        
        with torch.no_grad():
            for group in patch_groups:
                if len(group) == 0:
                    continue
                    
                imgs, gts = preprocess_patches_for_dcfm(group)
                if imgs is None:
                    continue
                    
                imgs = imgs.to(device)
                gts = gts.to(device)
                
                try:
                    predictions = dcfm_model(imgs, gts)
                    
                    if isinstance(predictions, (list, tuple)):
                        final_preds = predictions[-1]
                    else:
                        final_preds = predictions
                    
                    final_preds = torch.sigmoid(final_preds)
                    
                    for i in range(final_preds.shape[0]):
                        mask = final_preds[i, 0, :, :].cpu().numpy()
                        all_results.append(mask)
                        
                except Exception as e:
                    print(f"Error in PyTorch DCFM inference: {e}")
                    for _ in group:
                        dummy_mask = np.ones((224, 224), dtype=np.float32)
                        all_results.append(dummy_mask)
        return all_results


def stitch_patches(segmentation_results, rust_indices, patch_info, grid_info, original_size, overlap=32):
    """
    Stitch segmentation results back into a full image
    """
    rows, cols, step_size = grid_info
    width, height = original_size
    patch_size = 224
    
    result = np.zeros((height, width), dtype=np.float32)
    weight_map = np.zeros((height, width), dtype=np.float32)
    
    rust_idx_to_result = {}
    for i, rust_idx in enumerate(rust_indices):
        if i < len(segmentation_results):
            rust_idx_to_result[rust_idx] = segmentation_results[i]
    
    for patch_idx, (x, y, w, h) in enumerate(patch_info):
        if patch_idx in rust_idx_to_result:
            patch_output = rust_idx_to_result[patch_idx]
        else:
            patch_output = np.zeros((patch_size, patch_size), dtype=np.float32)
        
        end_x = min(x + w, width)
        end_y = min(y + h, height)
        
        actual_patch_h = end_y - y
        actual_patch_w = end_x - x
        
        if patch_output.shape != (actual_patch_h, actual_patch_w):
            patch_output_pil = Image.fromarray((patch_output * 255).astype(np.uint8))
            resized_patch = patch_output_pil.resize((actual_patch_w, actual_patch_h), Image.BILINEAR)
            patch_output_resized = np.array(resized_patch) / 255.0
        else:
            patch_output_resized = patch_output
        
        weight_mask = np.ones((actual_patch_h, actual_patch_w), dtype=np.float32)
        
        fade_width = min(overlap // 2, min(actual_patch_h, actual_patch_w) // 4)
        if fade_width > 0 and (actual_patch_h > fade_width * 2 and actual_patch_w > fade_width * 2):
            for i in range(fade_width):
                if i < actual_patch_h:
                    weight_mask[i, :] *= (i + 1) / fade_width
                if actual_patch_h - 1 - i >= 0:
                    weight_mask[actual_patch_h - 1 - i, :] *= (i + 1) / fade_width
            
            for j in range(fade_width):
                if j < actual_patch_w:
                    weight_mask[:, j] *= (j + 1) / fade_width
                if actual_patch_w - 1 - j >= 0:
                    weight_mask[:, actual_patch_w - 1 - j] *= (j + 1) / fade_width
        
        result[y:end_y, x:end_x] += patch_output_resized * weight_mask
        weight_map[y:end_y, x:end_x] += weight_mask
    
    weight_map = np.maximum(weight_map, 1e-8)
    result = result / weight_map
    
    return result


def inference_image(image: Image.Image, patch_size=224, overlap=32, confidence_threshold=0.7, image_hash=None, max_dim=2000):
    """
    Perform two-stage inference on a PIL Image
    """
    original_size = image.size
    
    # Stage 1: Patches and ViT
    print("Stage 1: Creating patches...")
    patches, patch_info, grid_info = create_patches(image, patch_size, overlap)
    
    cached_result = None
    if image_hash is not None:
        cached_result = load_classification_cache(image_hash, patch_size, overlap, max_dim, confidence_threshold)
        
    if cached_result is not None:
        rust_indices, predictions = cached_result
    else:
        print("Stage 1: Classifying with ViT...")
        rust_indices, predictions = classify_patches_with_vit(patches, confidence_threshold)
        if image_hash is not None:
            save_classification_cache(image_hash, rust_indices, predictions, patch_size, overlap, max_dim, confidence_threshold)
            
    rust_patches = [patches[i] for i in rust_indices]
    
    print(f"Found {len(rust_patches)} rust patches out of {len(patches)} total patches")
    
    # Stage 2: DCFM
    patch_groups = []
    if len(rust_patches) > 0:
        print("Stage 2: Running DCFM co-saliency segmentation on rust patches...")
        patch_groups = group_rust_patches(rust_patches, max_group_size=12)
        segmentation_results = run_dcfm_on_groups(patch_groups)
    else:
        print("No rust patches found, returning empty segmentation")
        segmentation_results = []
    
    # Stage 3: Stitching
    print("Stage 3: Stitching results...")
    stitched_result = stitch_patches(segmentation_results, rust_indices, patch_info, grid_info, original_size, overlap)
    
    result_image = (stitched_result * 255).astype(np.uint8)
    result_pil = Image.fromarray(result_image, mode='L')
    
    stats = {
        "total_patches": len(patches),
        "rust_patches": len(rust_patches),
        "rust_percentage": len(rust_patches) / len(patches) * 100 if len(patches) > 0 else 0,
        "patch_groups": len(patch_groups) if len(rust_patches) > 0 else 0,
        "original_size": original_size,
        "result_size": result_pil.size,
        "confidence_threshold": confidence_threshold,
        "processing_params": {
            "patch_size": patch_size,
            "overlap": overlap
        }
    }
    
    # Explicit garbage collection to free memory
    del patches, patch_info, grid_info, rust_patches, patch_groups, segmentation_results, stitched_result, result_image
    import gc
    gc.collect()
    
    return result_pil, stats


def load_models(vit_model_path: str = None, dcfm_model_path: str = None, gpu_id: str = "0", use_onnx_flag: bool = False):
    """
    Load PyTorch or ONNX models
    """
    global vit_model, vit_processor, dcfm_model, device, use_onnx
    use_onnx = use_onnx_flag
    
    # Set GPU
    os.environ["CUDA_VISIBLE_DEVICES"] = gpu_id
    
    success = True
    
    if use_onnx:
        device = "cpu"
        print(f"Using device: {device} | inference_engine: ONNX Runtime")
        
        try:
            import onnxruntime as ort
            # Configure ONNX Runtime SessionOptions for minimal memory footprint
            sess_options = ort.SessionOptions()
            sess_options.enable_cpu_mem_arena = False
            sess_options.add_session_config_entry("session.use_env_allocator", "1")
        except ImportError:
            print("Warning: onnxruntime not found. ONNX inference will not work.")
            return False
            
        # Load ViT model
        if vit_model_path and os.path.exists(vit_model_path):
            try:
                print(f"Loading ONNX ViT session from {vit_model_path}...")
                from transformers import ViTImageProcessor
                vit_model = ort.InferenceSession(vit_model_path, sess_options=sess_options, providers=['CPUExecutionProvider'])
                vit_processor = ViTImageProcessor.from_pretrained('google/vit-base-patch16-224')
                print(f"ONNX ViT model loaded successfully from {vit_model_path}")
            except Exception as e:
                print(f"Failed to load ViT model: {e}")
                vit_model = None
                success = False
        
        # Load DCFM model
        if dcfm_model_path and os.path.exists(dcfm_model_path):
            try:
                print(f"Loading ONNX DCFM session from {dcfm_model_path}...")
                dcfm_model = ort.InferenceSession(dcfm_model_path, sess_options=sess_options, providers=['CPUExecutionProvider'])
                print(f"ONNX DCFM model loaded from {dcfm_model_path}")
            except Exception as e:
                print(f"Failed to load DCFM model: {e}")
                dcfm_model = None
                success = False
        else:
            print("DCFM model path not provided or doesn't exist")
            success = False
    else:
        # PyTorch path - only import torch and related libraries here!
        import torch
        import torch.backends.cudnn as cudnn
        cudnn.benchmark = True
        device = torch.device('cuda' if torch.cuda.is_available() else 'cpu')
        print(f"Using device: {device} | inference_engine: PyTorch")
        
        # Load ViT model
        if vit_model_path and os.path.exists(vit_model_path):
            try:
                from transformers import ViTImageProcessor, ViTForImageClassification
                vit_processor = ViTImageProcessor.from_pretrained('google/vit-base-patch16-224')
                vit_model = ViTForImageClassification.from_pretrained('google/vit-base-patch16-224')
                vit_model.classifier = torch.nn.Linear(768, 2)
                vit_model.to(device)
                model_weights = torch.load(vit_model_path, map_location=device, weights_only=False)
                if hasattr(model_weights, 'state_dict'):
                    vit_model.load_state_dict(model_weights.state_dict())
                else:
                    vit_model.load_state_dict(model_weights)
                vit_model.eval()
                print(f"PyTorch ViT model loaded successfully from {vit_model_path}")
            except Exception as e:
                print(f"Failed to load ViT model: {e}")
                vit_model = None
                success = False
        
        # Load DCFM model
        if dcfm_model_path and os.path.exists(dcfm_model_path):
            try:
                from models.main import DCFM
                dcfm_model = DCFM()
                dcfm_model.to(device)
                dcfm_dict = torch.load(dcfm_model_path, map_location=device, weights_only=False)
                dcfm_model.dcfmnet.load_state_dict(dcfm_dict)
                dcfm_model.eval()
                dcfm_model.set_mode('test')
                print(f"PyTorch DCFM model loaded from {dcfm_model_path}")
            except Exception as e:
                print(f"Failed to load DCFM model: {e}")
                dcfm_model = None
                success = False
        else:
            print("DCFM model path not provided or doesn't exist")
            success = False
        
    return success


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Lifespan context manager for startup and shutdown events"""
    global vit_model, vit_processor, dcfm_model, device, use_onnx
    try:
        # Check command line args passed to parent python process
        sys_args = sys.argv
        use_onnx_val = '--onnx' in sys_args
        
        # Load correct defaults based on --onnx
        if use_onnx_val:
            vit_model_path = "./onnx_models/vit_model_quantized.onnx"
            dcfm_model_path = "./onnx_models/dcfm_model_dynamic.onnx"
        else:
            vit_model_path = "./crossvit/nwrdf_15.pth"
            dcfm_model_path = "./DCFM-master/best_ep12_Smeasure0.7256.pth"
            
        # Parse custom paths if present in sys.argv
        for i, arg in enumerate(sys_args):
            if arg == '--vit_model' and i + 1 < len(sys_args):
                vit_model_path = sys_args[i + 1]
            elif arg == '--dcfm_model' and i + 1 < len(sys_args):
                dcfm_model_path = sys_args[i + 1]
                
        gpu_id_val = "0"
        for i, arg in enumerate(sys_args):
            if arg == '--gpu_id' and i + 1 < len(sys_args):
                gpu_id_val = sys_args[i + 1]
                
        success = load_models(vit_model_path, dcfm_model_path, gpu_id_val, use_onnx_val)
        if success:
            print("Models loaded successfully on startup")
        else:
            print("Some models failed to load - check the logs above")
    except Exception as e:
        print(f"Error loading models on startup: {e}")
        
    yield
    print("Shutting down...")


# FastAPI app
app = FastAPI(
    title="Wheat Rust Segmentation API - ViT + DCFM ONNX Pipeline", 
    version="1.0.0",
    lifespan=lifespan
)


@app.get("/")
async def root():
    """Health check endpoint"""
    global use_onnx
    return {
        "message": "Wheat Rust Analysis API - ViT + DCFM Pipeline (ONNX Supported)", 
        "inference_engine": "ONNX Runtime" if use_onnx else "PyTorch",
        "endpoints": {
            "/classify": "Binary classification (rust present/absent)",
            "/segment": "Full segmentation (rust location masks)",
            "/segment_batch": "Batch segmentation processing",
            "/health": "System health and model status"
        },
        "version": "1.0.0"
    }


@app.get("/health")
async def health_check():
    """Health check endpoint"""
    global vit_model, vit_processor, dcfm_model, use_onnx
    status = {
        "vit_model": "loaded (ONNX)" if use_onnx and vit_model is not None else ("loaded" if vit_model is not None else "not loaded"),
        "vit_processor": "loaded" if vit_processor is not None else "not loaded", 
        "dcfm_model": "loaded (ONNX)" if use_onnx and dcfm_model is not None else ("loaded" if dcfm_model is not None else "not loaded")
    }
    
    available_endpoints = {
        "classification": vit_model is not None and vit_processor is not None,
        "segmentation": dcfm_model is not None and vit_model is not None and vit_processor is not None
    }
    
    if not available_endpoints["classification"] and not available_endpoints["segmentation"]:
        return {
            "status": "error", 
            "message": "No models loaded", 
            "models": status,
            "available_endpoints": available_endpoints,
            "inference_engine": "ONNX Runtime" if use_onnx else "PyTorch"
        }
    elif not available_endpoints["segmentation"]:
        return {
            "status": "partial", 
            "message": "Only classification available (DCFM model not loaded)", 
            "models": status,
            "available_endpoints": available_endpoints,
            "inference_engine": "ONNX Runtime" if use_onnx else "PyTorch"
        }
    else:
        return {
            "status": "healthy", 
            "message": "All endpoints ready", 
            "models": status,
            "available_endpoints": available_endpoints,
            "inference_engine": "ONNX Runtime" if use_onnx else "PyTorch"
        }


@app.post("/classify")
async def classify_image(
    file: UploadFile = File(...),
    patch_size: int = Form(224),
    overlap: int = Form(32),
    confidence_threshold: float = Form(0.5),
    max_dim: int = Form(2000)
):
    """
    Classify an uploaded image for wheat rust detection using ViT model
    """
    global vit_model, vit_processor
    
    if vit_model is None or vit_processor is None:
        raise HTTPException(status_code=500, detail="ViT model not loaded")
    
    if not file.content_type.startswith("image/"):
        raise HTTPException(status_code=400, detail="File must be an image")
    
    start_time = time.time()
    try:
        print(f"Classification: Received request for file: {file.filename}")
        image_bytes = await file.read()
        image_hash = hashlib.md5(image_bytes).hexdigest()
        image = Image.open(io.BytesIO(image_bytes)).convert('RGB')
        
        if max_dim > 0:
            image = resize_image_max_dim(image, max_dim)
            
        print("Classification: Creating patches...")
        patches, patch_info, grid_info = create_patches(image, patch_size, overlap)
        
        cached_result = load_classification_cache(image_hash, patch_size, overlap, max_dim, confidence_threshold)
        if cached_result is not None:
            rust_indices, predictions = cached_result
        else:
            print("Classification: Classifying with ViT...")
            rust_indices, predictions = classify_patches_with_vit(patches, confidence_threshold)
            save_classification_cache(image_hash, rust_indices, predictions, patch_size, overlap, max_dim, confidence_threshold)
        
        total_patches = len(patches)
        rust_patches_count = len(rust_indices)
        
        if total_patches == 0:
            overall_confidence = 0.0
        else:
            rust_ratio = rust_patches_count / total_patches
            if rust_patches_count > 0:
                rust_confidences = [predictions[i] for i in rust_indices]
                avg_rust_confidence = sum(rust_confidences) / len(rust_confidences)
            else:
                avg_rust_confidence = 0.0
            
            overall_confidence = (0.7 * avg_rust_confidence) + (0.3 * rust_ratio)
            overall_confidence = min(1.0, max(0.0, overall_confidence))
        
        elapsed = time.time() - start_time
        mem_usage = get_memory_usage_mb()
        print(f"Classification completed in {elapsed:.3f}s. Memory usage: {mem_usage:.2f} MB")
        
        stats = {
            "total_patches": total_patches,
            "rust_patches": rust_patches_count,
            "rust_percentage": (rust_patches_count / total_patches * 100) if total_patches > 0 else 0,
            "overall_confidence": round(overall_confidence, 3),
            "confidence_threshold": confidence_threshold,
            "processing_params": {
                "patch_size": patch_size,
                "overlap": overlap
            },
            "original_size": image.size,
            "time_taken_seconds": round(elapsed, 3),
            "memory_usage_mb": round(mem_usage, 2)
        }
        
        # Explicit garbage collection to free memory
        del patches, patch_info, grid_info, image, image_bytes
        import gc
        gc.collect()

        return {
            "success": True,
            "confidence": overall_confidence,
            "statistics": stats
        }
            
    except Exception as e:
        import traceback
        traceback.print_exc()
        raise HTTPException(status_code=500, detail=f"Error classifying image: {str(e)}")


@app.post("/segment")
async def segment_image(
    file: UploadFile = File(...),
    patch_size: int = Form(224),
    overlap: int = Form(32),
    return_format: str = Form("image"),  # "image" or "base64"
    confidence_threshold: float = Form(0.5),
    max_dim: int = Form(2000)
):
    """
    Segment an uploaded image for wheat rust detection using ViT + DCFM pipeline
    """
    global dcfm_model
    
    if dcfm_model is None:
        raise HTTPException(status_code=500, detail="DCFM model not loaded")
    
    if not file.content_type.startswith("image/"):
        raise HTTPException(status_code=400, detail="File must be an image")
    
    start_time = time.time()
    try:
        print(f"Segmentation: Received request for file: {file.filename}")
        image_bytes = await file.read()
        image_hash = hashlib.md5(image_bytes).hexdigest()
        image = Image.open(io.BytesIO(image_bytes)).convert('RGB')
        
        if max_dim > 0:
            image = resize_image_max_dim(image, max_dim)
            
        result_image, stats = inference_image(image, patch_size, overlap, confidence_threshold, image_hash=image_hash, max_dim=max_dim)
        
        elapsed = time.time() - start_time
        mem_usage = get_memory_usage_mb()
        print(f"Segmentation completed in {elapsed:.3f}s. Memory usage: {mem_usage:.2f} MB")
        
        stats["time_taken_seconds"] = round(elapsed, 3)
        stats["memory_usage_mb"] = round(mem_usage, 2)
        
        img_byte_arr = io.BytesIO()
        result_image.save(img_byte_arr, format='PNG')
        img_byte_arr.seek(0)
        
        # Explicit garbage collection to free memory
        del image, image_bytes, result_image
        import gc
        gc.collect()
        
        if return_format == "base64":
            img_base64 = base64.b64encode(img_byte_arr.getvalue()).decode('utf-8')
            del img_byte_arr
            gc.collect()
            return {
                "success": True,
                "image_base64": img_base64,
                "statistics": stats
            }
        else:
            response_content = img_byte_arr.getvalue()
            del img_byte_arr
            gc.collect()
            return Response(
                content=response_content,
                media_type="image/png",
                headers={
                    "Content-Disposition": f"attachment; filename=rust_segmentation_{file.filename}.png",
                    "X-Processing-Stats": json.dumps(stats)
                }
            )
            
    except Exception as e:
        import traceback
        traceback.print_exc()
        raise HTTPException(status_code=500, detail=f"Error processing image: {str(e)}")


@app.post("/segment_batch")
async def segment_batch(
    files: List[UploadFile] = File(...),
    patch_size: int = Form(224),
    overlap: int = Form(32),
    confidence_threshold: float = Form(0.7),
    max_dim: int = Form(2000)
):
    """
    Segment multiple images at once using ViT + DCFM pipeline
    """
    global dcfm_model
    
    if dcfm_model is None:
        raise HTTPException(status_code=500, detail="DCFM model not loaded")
    
    if len(files) > 5:
        raise HTTPException(status_code=400, detail="Maximum 5 images per batch")
    
    start_time = time.time()
    try:
        for file in files:
            if not file.content_type.startswith("image/"):
                results.append({
                    "filename": file.filename,
                    "success": False,
                    "error": "File must be an image"
                })
                continue
            
            try:
                image_bytes = await file.read()
                image_hash = hashlib.md5(image_bytes).hexdigest()
                image = Image.open(io.BytesIO(image_bytes)).convert('RGB')
                
                if max_dim > 0:
                    image = resize_image_max_dim(image, max_dim)
                    
                result_image, stats = inference_image(image, patch_size, overlap, confidence_threshold, image_hash=image_hash, max_dim=max_dim)
                
                img_byte_arr = io.BytesIO()
                result_image.save(img_byte_arr, format='PNG')
                img_base64 = base64.b64encode(img_byte_arr.getvalue()).decode('utf-8')
                
                results.append({
                    "filename": file.filename,
                    "success": True,
                    "image_base64": img_base64,
                    "statistics": stats
                })
                
                # Explicit garbage collection per loop iteration
                del image, image_bytes, result_image, img_byte_arr
                import gc
                gc.collect()
                
            except Exception as e:
                results.append({
                    "filename": file.filename,
                    "success": False,
                    "error": str(e)
                })
                
        elapsed = time.time() - start_time
        mem_usage = get_memory_usage_mb()
        print(f"Batch segmentation completed in {elapsed:.3f}s. Memory usage: {mem_usage:.2f} MB")
        
        return {
            "results": results,
            "performance": {
                "time_taken_seconds": round(elapsed, 3),
                "memory_usage_mb": round(mem_usage, 2)
            }
        }
    except Exception as e:
        import traceback
        traceback.print_exc()
        raise HTTPException(status_code=500, detail=f"Error in batch processing: {str(e)}")


def main():
    parser = argparse.ArgumentParser(description='Wheat Rust Segmentation API Server - ViT + DCFM Pipeline (ONNX Support)')
    
    parser.add_argument('--onnx', action='store_true', help='Use ONNX Runtime inference')
    parser.add_argument('--vit_model', help='Path to trained ViT model')
    parser.add_argument('--dcfm_model', help='Path to trained DCFM model')
    parser.add_argument('--gpu_id', default="0", help='GPU ID to use')
    parser.add_argument('--host', default="0.0.0.0", help='Host to bind to')
    parser.add_argument('--port', type=int, default=8000, help='Port to bind to')
    parser.add_argument('--reload', action='store_true', help='Enable auto-reload for development')
    
    args = parser.parse_args()
    
    # Start server
    uvicorn.run(
        "server_onnx:app",
        host=args.host,
        port=args.port,
        reload=args.reload
    )


if __name__ == "__main__":
    main()
