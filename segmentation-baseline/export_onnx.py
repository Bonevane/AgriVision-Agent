import argparse
import os
import sys
import torch
from pathlib import Path

# Add paths for models
sys.path.append('./crossvit')
sys.path.append('./DCFM-master')

from transformers import ViTImageProcessor, ViTForImageClassification
from models.main import DCFM

def export_vit(weights_path, output_path):
    print("Loading ViT model...")
    processor = ViTImageProcessor.from_pretrained('google/vit-base-patch16-224')
    model = ViTForImageClassification.from_pretrained('google/vit-base-patch16-224')
    model.classifier = torch.nn.Linear(768, 2)
    
    # Load weights
    model_weights = torch.load(weights_path, map_location='cpu', weights_only=False)
    # If the loaded weights is a model instance, get its state_dict
    if hasattr(model_weights, 'state_dict'):
        model.load_state_dict(model_weights.state_dict())
    else:
        model.load_state_dict(model_weights)
        
    model.eval()
    
    # Create dummy input: batch_size=1, channels=3, h=224, w=224
    dummy_input = torch.randn(1, 3, 224, 224)
    
    print(f"Exporting ViT to {output_path}...")
    torch.onnx.export(
        model,
        dummy_input,
        output_path,
        export_params=True,
        opset_version=14,
        do_constant_folding=True,
        input_names=['pixel_values'],
        output_names=['logits'],
        dynamic_axes={
            'pixel_values': {0: 'batch_size'},
            'logits': {0: 'batch_size'}
        }
    )
    print("ViT exported successfully!")

def export_dcfm(weights_path, output_path, dynamic=True, fixed_batch_size=12):
    print("Loading DCFM model...")
    model = DCFM()
    dcfm_dict = torch.load(weights_path, map_location='cpu')
    model.dcfmnet.load_state_dict(dcfm_dict)
    model.eval()
    model.set_mode('test')
    
    # Create dummy inputs
    batch_size = 1 if dynamic else fixed_batch_size
    dummy_x = torch.randn(batch_size, 3, 224, 224)
    dummy_gt = torch.randn(batch_size, 1, 224, 224)
    
    print(f"Exporting DCFM to {output_path} (dynamic={dynamic})...")
    
    if dynamic:
        dynamic_axes = {
            'x': {0: 'batch_size'},
            'gt': {0: 'batch_size'},
            'pred1': {0: 'batch_size'},
            'pred2': {0: 'batch_size'},
            'pred3': {0: 'batch_size'},
            'pred4': {0: 'batch_size'}
        }
    else:
        dynamic_axes = None
        
    # Since Decoder.forward returns a list of 4 predictions
    torch.onnx.export(
        model,
        (dummy_x, dummy_gt),
        output_path,
        export_params=True,
        opset_version=14,
        do_constant_folding=True,
        input_names=['x', 'gt'],
        output_names=['pred1', 'pred2', 'pred3', 'pred4'],
        dynamic_axes=dynamic_axes
    )
    print("DCFM exported successfully!")

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument("--vit-only", action="store_true", help="Skip the DCFM export (DCFM checkpoint isn't changing).")
    parser.add_argument("--vit-weights", default="./crossvit/nwrdf_15.pth")
    parser.add_argument("--vit-output", default="./onnx_models/vit_model.onnx")
    args = parser.parse_args()

    os.makedirs('./onnx_models', exist_ok=True)

    # Export ViT
    vit_weights = args.vit_weights
    vit_output = args.vit_output
    if os.path.exists(vit_weights):
        try:
            export_vit(vit_weights, vit_output)
        except Exception as e:
            print(f"Failed to export ViT: {e}")
    else:
        print(f"ViT weights not found at {vit_weights}")
        
    # Export DCFM
    if args.vit_only:
        print("--vit-only set, skipping DCFM export.")
    else:
        dcfm_weights = "./DCFM-master/best_ep12_Smeasure0.7256.pth"
        dcfm_output_dynamic = "./onnx_models/dcfm_model_dynamic.onnx"
        dcfm_output_fixed = "./onnx_models/dcfm_model_fixed12.onnx"

        if os.path.exists(dcfm_weights):
            # Try dynamic first
            try:
                export_dcfm(dcfm_weights, dcfm_output_dynamic, dynamic=True)
            except Exception as e:
                print(f"Failed to export dynamic DCFM: {e}")

            # Also export fixed batch size of 12 as a robust fallback
            try:
                export_dcfm(dcfm_weights, dcfm_output_fixed, dynamic=False, fixed_batch_size=12)
            except Exception as e:
                print(f"Failed to export fixed DCFM: {e}")
        else:
            print(f"DCFM weights not found at {dcfm_weights}")
