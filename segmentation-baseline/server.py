from fastapi import FastAPI, File, Form, UploadFile, HTTPException
from fastapi.responses import Response
import torch
import torch.backends.cudnn as cudnn
import torch.nn.functional as F
from torch.autograd import Variable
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

# Add paths for our models
sys.path.append('./crossvit')
sys.path.append('./DCFM-master')

# Import our models  
try:
    from models.main import DCFM
    from util import save_tensor_img
    from dataset import FixedResize, Compose, ToTensor, Normalize
except ImportError:
    print("Warning: DCFM modules not found. Make sure DCFM-master is in the correct path.")
    DCFM = None

# Import ViT components
try:
    from transformers import ViTImageProcessor, ViTForImageClassification
    print("Transformers library imported successfully")
except ImportError:
    print("Warning: transformers library not found. ViT classification will not work.")
    ViTImageProcessor = None
    ViTForImageClassification = None

import torchvision.transforms as transforms
import math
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

# Global model variables
vit_model = None
vit_processor = None
dcfm_model = None
device = None


def create_patches(image, patch_size=224, overlap=32):
    """
    Create overlapping patches from a large image for ViT classification
    
    Args:
        image: PIL Image
        patch_size: Size of each patch (default 224 for ViT)
        overlap: Overlap between patches (default 32)
    
    Returns:
        patches: List of PIL Image patches
        patch_info: List of (x, y, w, h) coordinates for each patch
        grid_info: (rows, cols, step_size) for reconstruction
    """
    import math
    width, height = image.size
    step_size = patch_size - overlap
    
    # Calculate number of patches needed
    cols = math.ceil((width - overlap) / step_size)
    rows = math.ceil((height - overlap) / step_size)
    
    patches = []
    patch_info = []
    
    for row in range(rows):
        for col in range(cols):
            # Calculate patch coordinates
            x = col * step_size
            y = row * step_size
            
            # Ensure patch doesn't exceed image boundaries
            x = min(x, width - patch_size)
            y = min(y, height - patch_size)
            
            # Extract patch
            patch = image.crop((x, y, x + patch_size, y + patch_size))
            patches.append(patch)
            patch_info.append((x, y, patch_size, patch_size))
    
    return patches, patch_info, (rows, cols, step_size)


def classify_patches_with_vit(patches, confidence_threshold=0.5):
    """
    Classify patches using ViT model into rust/non-rust
    
    Args:
        patches: List of PIL Image patches
        confidence_threshold: Minimum confidence threshold for rust classification (default: 0.5)
    
    Returns:
        rust_indices: List of indices of patches classified as rust
        predictions: List of classification probabilities
    """
    global vit_model, vit_processor, device
    
    if vit_model is None or vit_processor is None:
        # Fallback: return all patches as rust
        print("Warning: ViT model or processor not loaded. Treating all patches as rust.")
        return list(range(len(patches))), [1.0] * len(patches)
    
    if len(patches) == 0:
        return [], []
    
    try:
        vit_model.eval()
        rust_indices = []
        predictions = []
        
        with torch.no_grad():
            # Process patches in batches to manage memory
            batch_size = 8  # Restore original batch size for better efficiency
            
            for i in range(0, len(patches), batch_size):
                batch_patches = patches[i:i + batch_size]
                
                # Convert PIL patches to tensors for processor
                # The processor expects PIL images, so we can pass them directly
                batch_images = []
                for patch in batch_patches:
                    # Ensure patch is RGB and correct size (224x224)
                    patch_rgb = patch.convert('RGB')
                    if patch_rgb.size != (224, 224):
                        patch_rgb = patch_rgb.resize((224, 224), Image.LANCZOS)
                    batch_images.append(patch_rgb)
                
                # Process with ViT processor (same as in test.py)
                inputs = vit_processor(images=batch_images, return_tensors="pt", do_rescale=False)
                inputs = {k: v.to(device) for k, v in inputs.items()}
                
                # Run inference
                outputs = vit_model(**inputs)
                logits = outputs.logits  # Shape: [batch_size, 2]
                
                # Get predictions (0=non-rust, 1=rust)
                batch_predictions = torch.argmax(logits, dim=1)  # Shape: [batch_size]
                
                # Get probabilities for rust class (class 1)
                probs = torch.softmax(logits, dim=1)
                rust_probs = probs[:, 1]  # Probability of rust class
                
                # Add to results using confidence threshold
                for j, prob in enumerate(rust_probs):
                    global_idx = i + j
                    prob_value = prob.item()
                    predictions.append(prob_value)
                    
                    # Only classify as rust if probability exceeds threshold
                    if prob_value >= confidence_threshold:
                        rust_indices.append(global_idx)
                
                # Clear batch from GPU memory
                del inputs, outputs, logits, probs, rust_probs
                torch.cuda.empty_cache()
        
        print(f"ViT classified {len(rust_indices)} patches as rust out of {len(patches)} total patches (threshold: {confidence_threshold})")
        return rust_indices, predictions
        
    except Exception as e:
        print(f"Error in ViT classification: {e}")
        # Fallback: return all patches as rust
        return list(range(len(patches))), [1.0] * len(patches)


def group_rust_patches(rust_patches, max_group_size=12):
    """
    Group rust patches for co-saliency detection
    
    Args:
        rust_patches: List of PIL Image patches classified as rust
        max_group_size: Maximum number of patches per group for DCFM
    
    Returns:
        patch_groups: List of groups, each containing max_group_size patches
    """
    groups = []
    for i in range(0, len(rust_patches), max_group_size):
        group = rust_patches[i:i + max_group_size]
        if len(group) > 0:  # Only add non-empty groups
            groups.append(group)
    
    return groups


def preprocess_patches_for_dcfm(patches):
    """
    Preprocess patches for DCFM input
    
    Args:
        patches: List of PIL Image patches
    
    Returns:
        tensor: Torch tensor ready for DCFM input
    """
    if not patches:
        return None
        
    img_size = 224
    
    # Use DCFM's preprocessing pipeline
    transform = Compose([
        FixedResize(img_size),
        ToTensor(),
        Normalize(mean=[0.485, 0.456, 0.406], std=[0.229, 0.224, 0.225])
    ])
    
    # Create batch tensor
    batch_size = len(patches)
    imgs = torch.zeros(batch_size, 3, img_size, img_size)
    gts = torch.zeros(batch_size, 1, img_size, img_size)  # Dummy ground truth for test mode
    
    for idx, patch in enumerate(patches):
        # Ensure patch is RGB
        patch = patch.convert('RGB')
        # Create dummy ground truth (grayscale version)
        gt = patch.convert('L')
        
        # Apply transforms
        img_tensor, gt_tensor = transform(patch, gt)
        imgs[idx] = img_tensor
        gts[idx] = gt_tensor
    
    return imgs, gts


def run_dcfm_on_groups(patch_groups):
    """
    Run DCFM co-saliency detection on groups of rust patches
    
    Args:
        patch_groups: List of groups, each containing patches
    
    Returns:
        segmentation_results: List of segmentation masks for each patch
    """
    global dcfm_model, device
    
    if dcfm_model is None:
        print("Warning: DCFM model not loaded. Returning dummy segmentations.")
        # Return dummy segmentations
        all_results = []
        for group in patch_groups:
            for _ in group:
                # Create dummy segmentation (white mask)
                dummy_mask = np.ones((224, 224), dtype=np.float32)
                all_results.append(dummy_mask)
        return all_results
    
    all_results = []
    
    dcfm_model.eval()
    dcfm_model.set_mode('test')
    
    with torch.no_grad():
        for group in patch_groups:
            if len(group) == 0:
                continue
                
            # Preprocess group
            imgs, gts = preprocess_patches_for_dcfm(group)
            
            if imgs is None:
                continue
                
            # Move to device
            imgs = imgs.to(device)
            gts = gts.to(device)
            
            try:
                # Run DCFM inference
                predictions = dcfm_model(imgs, gts)
                
                # Get final predictions (last output)
                if isinstance(predictions, (list, tuple)):
                    final_preds = predictions[-1]
                else:
                    final_preds = predictions
                
                # Apply sigmoid
                final_preds = torch.sigmoid(final_preds)
                
                # Convert to numpy and add to results
                for i in range(final_preds.shape[0]):
                    mask = final_preds[i, 0, :, :].cpu().numpy()  # [H, W]
                    all_results.append(mask)
                    
            except Exception as e:
                print(f"Error in DCFM inference: {e}")
                # Add dummy results for this group
                for _ in group:
                    dummy_mask = np.ones((224, 224), dtype=np.float32)
                    all_results.append(dummy_mask)
    
    return all_results


def stitch_patches(segmentation_results, rust_indices, patch_info, grid_info, original_size, overlap=32):
    """
    Stitch segmentation results back into a full image
    Only rust patches have segmentation results, others are set to black
    
    Args:
        segmentation_results: List of numpy arrays (segmentation masks for rust patches)
        rust_indices: List of indices indicating which patches were classified as rust
        patch_info: List of (x, y, w, h) coordinates for each patch
        grid_info: (rows, cols, step_size) from patch creation
        original_size: (width, height) of original image
        overlap: Overlap used during patch creation
    
    Returns:
        stitched_image: numpy array of stitched result
    """
    rows, cols, step_size = grid_info
    width, height = original_size
    patch_size = 224
    
    # Create output canvas
    result = np.zeros((height, width), dtype=np.float32)
    weight_map = np.zeros((height, width), dtype=np.float32)
    
    # Create mapping from rust indices to segmentation results
    rust_idx_to_result = {}
    for i, rust_idx in enumerate(rust_indices):
        if i < len(segmentation_results):
            rust_idx_to_result[rust_idx] = segmentation_results[i]
    
    # Stitch patches
    for patch_idx, (x, y, w, h) in enumerate(patch_info):
        # Check if this patch was classified as rust
        if patch_idx in rust_idx_to_result:
            patch_output = rust_idx_to_result[patch_idx]
        else:
            # Non-rust patch - set to black (no disease)
            patch_output = np.zeros((patch_size, patch_size), dtype=np.float32)
        
        # Calculate actual region to place (handle boundary cases)
        end_x = min(x + w, width)
        end_y = min(y + h, height)
        
        actual_patch_h = end_y - y
        actual_patch_w = end_x - x
        
        # Resize model output to match the actual patch size in the original image
        if patch_output.shape != (actual_patch_h, actual_patch_w):
            # Convert to PIL for resizing
            patch_output_pil = Image.fromarray((patch_output * 255).astype(np.uint8))
            resized_patch = patch_output_pil.resize((actual_patch_w, actual_patch_h), Image.BILINEAR)
            patch_output_resized = np.array(resized_patch) / 255.0
        else:
            patch_output_resized = patch_output
        
        # Create weight mask for this specific patch size
        weight_mask = np.ones((actual_patch_h, actual_patch_w), dtype=np.float32)
        
        # Apply gradual fade at borders for smooth blending (only if we have overlap)
        fade_width = min(overlap // 2, min(actual_patch_h, actual_patch_w) // 4)
        if fade_width > 0 and (actual_patch_h > fade_width * 2 and actual_patch_w > fade_width * 2):
            # Top and bottom fade
            for i in range(fade_width):
                if i < actual_patch_h:
                    weight_mask[i, :] *= (i + 1) / fade_width
                if actual_patch_h - 1 - i >= 0:
                    weight_mask[actual_patch_h - 1 - i, :] *= (i + 1) / fade_width
            
            # Left and right fade
            for j in range(fade_width):
                if j < actual_patch_w:
                    weight_mask[:, j] *= (j + 1) / fade_width
                if actual_patch_w - 1 - j >= 0:
                    weight_mask[:, actual_patch_w - 1 - j] *= (j + 1) / fade_width
        
        # Add weighted patch to result
        result[y:end_y, x:end_x] += patch_output_resized * weight_mask
        weight_map[y:end_y, x:end_x] += weight_mask
    
    # Normalize by weight map to handle overlapping regions
    weight_map = np.maximum(weight_map, 1e-8)  # Avoid division by zero
    result = result / weight_map
    
    return result


def inference_image(image: Image.Image, patch_size=224, overlap=32, confidence_threshold=0.7):
    """
    Perform two-stage inference on a PIL Image:
    1. ViT classification to identify rust patches
    2. DCFM co-saliency segmentation on rust patches
    
    Args:
        image: PIL Image
        patch_size: Size of patches (default 224 for ViT)
        overlap: Overlap between patches (default 32)
        confidence_threshold: Minimum confidence threshold for rust classification (default: 0.7)
    
    Returns:
        result_image: PIL Image of segmentation result
        stats: Dictionary with processing statistics
    """
    global vit_model, dcfm_model, device
    
    original_size = image.size
    
    # Stage 1: Create patches and classify with ViT
    print("Stage 1: Creating patches and classifying with ViT...")
    patches, patch_info, grid_info = create_patches(image, patch_size, overlap)
    
    # Classify patches
    rust_indices, predictions = classify_patches_with_vit(patches, confidence_threshold)
    
    # Extract rust patches
    rust_patches = [patches[i] for i in rust_indices]
    
    print(f"Found {len(rust_patches)} rust patches out of {len(patches)} total patches")
    
    # Stage 2: Group rust patches and run DCFM
    if len(rust_patches) > 0:
        print("Stage 2: Running DCFM co-saliency segmentation on rust patches...")
        patch_groups = group_rust_patches(rust_patches, max_group_size=12)
        segmentation_results = run_dcfm_on_groups(patch_groups)
    else:
        print("No rust patches found, returning empty segmentation")
        segmentation_results = []
    
    # Stage 3: Stitch results back together
    print("Stage 3: Stitching results...")
    stitched_result = stitch_patches(segmentation_results, rust_indices, patch_info, grid_info, original_size, overlap)
    
    # Convert to 0-255 and return as PIL Image
    result_image = (stitched_result * 255).astype(np.uint8)
    result_pil = Image.fromarray(result_image, mode='L')
    
    # Prepare statistics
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
    
    return result_pil, stats


def load_models(vit_model_path: str = None, dcfm_model_path: str = None, gpu_id: str = "0"):
    """
    Load both ViT and DCFM models
    
    Args:
        vit_model_path: Path to the ViT classification model
        dcfm_model_path: Path to the DCFM segmentation model
        gpu_id: GPU ID to use
    
    Returns:
        success: Boolean indicating if models were loaded successfully
    """
    global vit_model, vit_processor, dcfm_model, device
    
    # Set GPU
    os.environ["CUDA_VISIBLE_DEVICES"] = gpu_id
    cudnn.benchmark = True
    device = torch.device('cuda' if torch.cuda.is_available() else 'cpu')
    print(f"Using device: {device}")
    
    success = True
    
    # Load ViT model
    if vit_model_path and os.path.exists(vit_model_path):
        try:
            print(f"Loading ViT model from {vit_model_path}...")
            
            if ViTForImageClassification is not None and ViTImageProcessor is not None:
                # Load processor (same as in test.py)
                vit_processor = ViTImageProcessor.from_pretrained('google/vit-base-patch16-224')
                
                # Load model architecture (same as in test.py)
                vit_model = ViTForImageClassification.from_pretrained('google/vit-base-patch16-224')
                vit_model.classifier = torch.nn.Linear(768, 2)  # 2 classes: non-rust, rust
                vit_model.to(device)
                
                # Load trained weights (exactly like test.py)
                model_weights = torch.load(vit_model_path, map_location=device, weights_only=False)
                vit_model.load_state_dict(model_weights.state_dict())
                vit_model.eval()
                
                print(f'ViT model loaded successfully from {vit_model_path}')
            else:
                print("ViT classes not available (transformers library missing)")
                success = False
                
        except Exception as e:
            print(f"Failed to load ViT model: {e}")
            vit_model = None
            success = False
    else:
        print("ViT model path not provided or doesn't exist - will use fallback classification")
    
    # Load DCFM model
    if dcfm_model_path and os.path.exists(dcfm_model_path):
        try:
            print(f"Loading DCFM model from {dcfm_model_path}...")
            if DCFM is not None:
                dcfm_model = DCFM()
                dcfm_model.to(device)
                dcfm_dict = torch.load(dcfm_model_path, map_location=device, weights_only=False)
                dcfm_model.dcfmnet.load_state_dict(dcfm_dict)
                dcfm_model.eval()
                dcfm_model.set_mode('test')
                print(f'DCFM model loaded from {dcfm_model_path}')
            else:
                print("DCFM module not available")
                success = False
        except Exception as e:
            print(f"Failed to load DCFM model: {e}")
            success = False
    else:
        print("DCFM model path not provided or doesn't exist")
        success = False
    
    return success


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Lifespan context manager for startup and shutdown events"""
    # Startup
    global vit_model, vit_processor, dcfm_model, device
    try:
        # Default model paths - adjust these based on your setup
        dcfm_model_path = "./DCFM-master/best_ep12_Smeasure0.7256.pth"
        vit_model_path = "./crossvit/nwrdf_15.pth"  # Default ViT model path
        gpu_id_val = "0"  # Default GPU
            
        success = load_models(vit_model_path, dcfm_model_path, gpu_id_val)
        if success:
            print("Models loaded successfully on startup")
        else:
            print("Some models failed to load - check the logs above")
    except Exception as e:
        print(f"Error loading models on startup: {e}")
        print("You can manually load models by calling the server with model arguments")
    
    yield
    
    # Shutdown (cleanup if needed)
    print("Shutting down...")


# FastAPI app
app = FastAPI(
    title="Wheat Rust Segmentation API - ViT + DCFM Pipeline", 
    version="1.0.0",
    lifespan=lifespan
)


@app.get("/")
async def root():
    """Health check endpoint"""
    return {
        "message": "Wheat Rust Analysis API - ViT + DCFM Pipeline", 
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
    global vit_model, vit_processor, dcfm_model
    status = {
        "vit_model": "loaded" if vit_model is not None else "not loaded",
        "vit_processor": "loaded" if vit_processor is not None else "not loaded", 
        "dcfm_model": "loaded" if dcfm_model is not None else "not loaded"
    }
    
    # Check which endpoints are available
    available_endpoints = {
        "classification": vit_model is not None and vit_processor is not None,
        "segmentation": dcfm_model is not None and vit_model is not None and vit_processor is not None
    }
    
    if not available_endpoints["classification"] and not available_endpoints["segmentation"]:
        return {
            "status": "error", 
            "message": "No models loaded", 
            "models": status,
            "available_endpoints": available_endpoints
        }
    elif not available_endpoints["segmentation"]:
        return {
            "status": "partial", 
            "message": "Only classification available (DCFM model not loaded)", 
            "models": status,
            "available_endpoints": available_endpoints
        }
    else:
        return {
            "status": "healthy", 
            "message": "All endpoints ready", 
            "models": status,
            "available_endpoints": available_endpoints
        }


@app.post("/classify")
async def classify_image(
    file: UploadFile = File(...),
    patch_size: int = Form(224),
    overlap: int = Form(32),
    confidence_threshold: float = Form(0.5)
):
    """
    Classify an uploaded image for wheat rust detection using ViT model only
    Returns binary classification (rust present/absent) with confidence score
    
    Args:
        file: Uploaded image file
        patch_size: Size of patches for processing (default: 224)
        overlap: Overlap between patches (default: 32)
        confidence_threshold: Minimum confidence threshold for positive classification
    
    Returns:
        JSON with classification result and confidence score
    """
    global vit_model, vit_processor
    
    if vit_model is None or vit_processor is None:
        raise HTTPException(status_code=500, detail="ViT model not loaded")
    
    # Validate file type
    if not file.content_type.startswith("image/"):
        raise HTTPException(status_code=400, detail="File must be an image")
    
    start_time = time.time()
    try:
        # Read image
        image_bytes = await file.read()
        image = Image.open(io.BytesIO(image_bytes)).convert('RGB')
        
        # Stage 1: Create patches and classify with ViT (same as segmentation)
        print("Classification: Creating patches and classifying with ViT...")
        patches, patch_info, grid_info = create_patches(image, patch_size, overlap)
        
        # Classify patches
        rust_indices, predictions = classify_patches_with_vit(patches, confidence_threshold)
        
        # Calculate overall confidence based on rust patch ratio and average prediction scores
        total_patches = len(patches)
        rust_patches_count = len(rust_indices)
        
        if total_patches == 0:
            overall_confidence = 0.0
        else:
            # Calculate rust ratio
            rust_ratio = rust_patches_count / total_patches
            
            # Calculate average confidence of rust predictions
            if rust_patches_count > 0:
                rust_confidences = [predictions[i] for i in rust_indices]
                avg_rust_confidence = sum(rust_confidences) / len(rust_confidences)
            else:
                avg_rust_confidence = 0.0
            
            # Combine rust ratio and confidence (weighted average)
            # Give more weight to average confidence, but consider rust ratio too
            overall_confidence = (0.7 * avg_rust_confidence) + (0.3 * rust_ratio)
            overall_confidence = min(1.0, max(0.0, overall_confidence))  # Clamp to [0, 1]
        
        print(f"Classification result: {rust_patches_count}/{total_patches} patches classified as rust")
        print(f"Overall confidence: {overall_confidence:.3f}")
        
        elapsed = time.time() - start_time
        mem_usage = get_memory_usage_mb()
        print(f"Classification completed in {elapsed:.3f}s. Memory usage: {mem_usage:.2f} MB")
        
        # Prepare detailed statistics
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
        
        # Return classification result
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
    confidence_threshold: float = Form(0.5)  # Add confidence threshold support
):
    """
    Segment an uploaded image for wheat rust detection using ViT + DCFM pipeline
    
    Args:
        file: Uploaded image file
        patch_size: Size of patches for processing (default: 224)
        overlap: Overlap between patches (default: 32)
        return_format: Return format - "image" returns PNG bytes, "base64" returns base64 string
        confidence_threshold: Confidence threshold for processing (currently not used in pipeline but available for future use)
    
    Returns:
        Segmentation mask as PNG image or base64 encoded string with processing statistics
    """
    global dcfm_model
    
    if dcfm_model is None:
        raise HTTPException(status_code=500, detail="DCFM model not loaded")
    
    # Validate file type
    if not file.content_type.startswith("image/"):
        raise HTTPException(status_code=400, detail="File must be an image")
    
    start_time = time.time()
    try:
        # Read image
        image_bytes = await file.read()
        image = Image.open(io.BytesIO(image_bytes)).convert('RGB')
        
        # Perform two-stage inference
        result_image, stats = inference_image(image, patch_size, overlap, confidence_threshold)
        
        elapsed = time.time() - start_time
        mem_usage = get_memory_usage_mb()
        print(f"Segmentation completed in {elapsed:.3f}s. Memory usage: {mem_usage:.2f} MB")
        
        stats["time_taken_seconds"] = round(elapsed, 3)
        stats["memory_usage_mb"] = round(mem_usage, 2)
        
        # Convert result to bytes
        img_byte_arr = io.BytesIO()
        result_image.save(img_byte_arr, format='PNG')
        img_byte_arr.seek(0)
        
        if return_format == "base64":
            # Return as base64 string with stats
            img_base64 = base64.b64encode(img_byte_arr.getvalue()).decode('utf-8')
            return {
                "success": True,
                "image_base64": img_base64,
                "statistics": stats
            }
        else:
            # Return as image bytes
            return Response(
                content=img_byte_arr.getvalue(),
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
    confidence_threshold: float = Form(0.7)
):
    """
    Segment multiple images at once using ViT + DCFM pipeline
    
    Args:
        files: List of uploaded image files
        patch_size: Size of patches for processing (default: 224)
        overlap: Overlap between patches (default: 32)
        confidence_threshold: Confidence threshold for rust classification (default: 0.7)
    
    Returns:
        List of base64 encoded segmentation results with statistics
    """
    global dcfm_model
    
    if dcfm_model is None:
        raise HTTPException(status_code=500, detail="DCFM model not loaded")
    
    if len(files) > 5:  # Limit batch size for memory
        raise HTTPException(status_code=400, detail="Maximum 5 images per batch")
    
    start_time = time.time()
    results = []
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
                # Read image
                image_bytes = await file.read()
                image = Image.open(io.BytesIO(image_bytes)).convert('RGB')
                
                # Perform two-stage inference
                result_image, stats = inference_image(image, patch_size, overlap, confidence_threshold)
                
                # Convert to base64
                img_byte_arr = io.BytesIO()
                result_image.save(img_byte_arr, format='PNG')
                img_base64 = base64.b64encode(img_byte_arr.getvalue()).decode('utf-8')
                
                results.append({
                    "filename": file.filename,
                    "success": True,
                    "image_base64": img_base64,
                    "statistics": stats
                })
                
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
    parser = argparse.ArgumentParser(description='Wheat Rust Segmentation API Server - ViT + DCFM Pipeline')
    
    # Set default values
    parser.add_argument('--vit_model', default="./crossvit/nwrdf_15.pth", 
                       help='Path to trained ViT classification model')
    parser.add_argument('--dcfm_model', default="./DCFM-master/best_ep12_Smeasure0.7256.pth", 
                       help='Path to trained DCFM segmentation model')
    parser.add_argument('--gpu_id', default="0", help='GPU ID to use')
    parser.add_argument('--host', default="0.0.0.0", help='Host to bind to')
    parser.add_argument('--port', type=int, default=8000, help='Port to bind to')
    parser.add_argument('--reload', action='store_true', help='Enable auto-reload for development')
    
    args = parser.parse_args()
    
    # Load models manually if not loaded on startup
    global vit_model, vit_processor, dcfm_model
    if dcfm_model is None or vit_model is None:
        try:
            success = load_models(args.vit_model, args.dcfm_model, args.gpu_id)
            if not success:
                print("Warning: Some models could not be loaded")
                print("Server will start but segmentation endpoints may not work correctly")
        except Exception as e:
            print(f"Warning: Could not load models: {e}")
            print("Server will start but segmentation endpoints will not work until models are loaded")
    
    # Start server
    uvicorn.run(
        "server:app",
        host=args.host,
        port=args.port,
        reload=args.reload
    )


if __name__ == "__main__":
    main()
