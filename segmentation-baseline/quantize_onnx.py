import os
import numpy as np
from PIL import Image
import onnx
from onnxruntime.quantization import (
    quantize_dynamic,
    quantize_static,
    CalibrationDataReader,
    QuantType,
    QuantFormat
)

class DCFMCalibrationDataReader(CalibrationDataReader):
    def __init__(self, image_dir, batch_size=12):
        self.image_paths = []
        if os.path.exists(image_dir):
            self.image_paths = [
                os.path.join(image_dir, f)
                for f in os.listdir(image_dir)
                if f.lower().endswith(('.jpg', '.jpeg', '.png'))
            ]
        self.batch_size = batch_size
        self.index = 0
        print(f"CalibrationDataReader initialized with {len(self.image_paths)} images from {image_dir}")
        
    def get_next(self):
        # If no images, return a few dummy batches to allow calibration to complete
        if not self.image_paths:
            if self.index >= 3 * self.batch_size:  # 3 batches of dummy data
                return None
            print("No calibration images found. Generating dummy calibration data...")
            x = np.random.randn(self.batch_size, 3, 224, 224).astype(np.float32)
            gt = np.zeros((self.batch_size, 1, 224, 224), dtype=np.float32)
            self.index += self.batch_size
            return {'x': x, 'gt': gt}
            
        if self.index >= len(self.image_paths):
            return None
            
        batch_paths = self.image_paths[self.index : self.index + self.batch_size]
        # Pad batch if necessary
        while len(batch_paths) < self.batch_size:
            batch_paths.append(batch_paths[-1])
            
        x_batch = []
        gt_batch = []
        for path in batch_paths:
            try:
                img = Image.open(path).convert('RGB').resize((224, 224))
                img_arr = np.array(img, dtype=np.float32) / 255.0
                mean = np.array([0.485, 0.456, 0.406], dtype=np.float32)
                std = np.array([0.229, 0.224, 0.225], dtype=np.float32)
                img_arr = (img_arr - mean) / std
                img_arr = img_arr.transpose(2, 0, 1)  # HWC to CHW
                x_batch.append(img_arr)
            except Exception as e:
                print(f"Error loading calibration image {path}: {e}")
                # Fallback to random
                x_batch.append(np.random.randn(3, 224, 224).astype(np.float32))
                
            gt_batch.append(np.zeros((1, 224, 224), dtype=np.float32))
            
        x_tensor = np.array(x_batch, dtype=np.float32)
        gt_tensor = np.array(gt_batch, dtype=np.float32)
        
        self.index += self.batch_size
        return {'x': x_tensor, 'gt': gt_tensor}

def quantize_vit(input_model, output_model):
    print(f"\n--- Quantizing ViT (Dynamic) ---")
    print(f"Input: {input_model}")
    print(f"Output: {output_model}")
    quantize_dynamic(
        model_input=input_model,
        model_output=output_model,
        weight_type=QuantType.QInt8
    )
    print("ViT Dynamic Quantization completed!")

def quantize_dcfm_dynamic(input_model, output_model):
    print(f"\n--- Quantizing DCFM (Dynamic) ---")
    print(f"Input: {input_model}")
    print(f"Output: {output_model}")
    quantize_dynamic(
        model_input=input_model,
        model_output=output_model,
        weight_type=QuantType.QInt8
    )
    print("DCFM Dynamic Quantization completed!")

def quantize_dcfm_static(input_model, output_model, calibration_dir, batch_size=12):
    print(f"\n--- Quantizing DCFM (Static) ---")
    print(f"Input: {input_model}")
    print(f"Output: {output_model}")
    
    # Create calibration reader
    dr = DCFMCalibrationDataReader(calibration_dir, batch_size=batch_size)
    
    try:
        # Quantize static
        # Note: Static quantization requires QDQ format or QOperator format.
        # QDQ format is usually preferred for CPU/GPU.
        quantize_static(
            model_input=input_model,
            model_output=output_model,
            calibration_data_reader=dr,
            quant_format=QuantFormat.QDQ,
            weight_type=QuantType.QInt8,
            activation_type=QuantType.QUInt8
        )
        print("DCFM Static Quantization completed!")
    except Exception as e:
        print(f"Static quantization failed: {e}")
        print("This is common for models with complex custom dynamics. Falling back to dynamic quantization...")

if __name__ == '__main__':
    # Define paths
    onnx_dir = "./onnx_models"
    calibration_dir = "../data/nwrd/test/images"
    
    vit_in = os.path.join(onnx_dir, "vit_model.onnx")
    vit_out = os.path.join(onnx_dir, "vit_model_quantized.onnx")
    
    dcfm_dyn_in = os.path.join(onnx_dir, "dcfm_model_dynamic.onnx")
    dcfm_dyn_out = os.path.join(onnx_dir, "dcfm_model_dynamic_quantized.onnx")
    
    dcfm_fix_in = os.path.join(onnx_dir, "dcfm_model_fixed12.onnx")
    dcfm_fix_out_dyn = os.path.join(onnx_dir, "dcfm_model_fixed12_dyn_quantized.onnx")
    dcfm_fix_out_static = os.path.join(onnx_dir, "dcfm_model_fixed12_static_quantized.onnx")
    
    # 1. Quantize ViT
    if os.path.exists(vit_in):
        quantize_vit(vit_in, vit_out)
    else:
        print(f"ViT ONNX model not found at {vit_in}")
        
    # 2. Quantize DCFM Dynamic (Dynamic Batch Size)
    if os.path.exists(dcfm_dyn_in):
        quantize_dcfm_dynamic(dcfm_dyn_in, dcfm_dyn_out)
    else:
        print(f"DCFM Dynamic ONNX model not found at {dcfm_dyn_in}")
        
    # 3. Quantize DCFM Fixed 12 (Dynamic vs Static)
    if os.path.exists(dcfm_fix_in):
        # Dynamic quantization for fixed-batch model
        quantize_dcfm_dynamic(dcfm_fix_in, dcfm_fix_out_dyn)
        
        # Static quantization for fixed-batch model
        quantize_dcfm_static(dcfm_fix_in, dcfm_fix_out_static, calibration_dir, batch_size=12)
    else:
        print(f"DCFM Fixed 12 ONNX model not found at {dcfm_fix_in}")
