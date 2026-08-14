from langchain_core.tools import tool
from typing import List, Optional
import logging
import os
import json
import requests
import base64
from PIL import Image, ImageDraw, ImageChops, ImageFilter
import numpy as np
import io

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

# Segmentation endpoint configuration
SEGMENTATION_ENDPOINT = "http://localhost:8000/segment"
DOWNLOADS_FOLDER = "downloads"

# Create downloads directory if it doesn't exist
if not os.path.exists(DOWNLOADS_FOLDER):
    os.makedirs(DOWNLOADS_FOLDER)

@tool
def rust_segmentation_tool(image_path: str) -> str:
    """
    Performs detailed segmentation analysis of rust-infected wheat plant images.
    Quantifies rust-affected areas, counts pustules, and assesses severity levels.
    Use this tool after rust_detection_tool for detailed analysis of infection extent.

    Args:
        image_path (str): Path to the image file to segment.

    Returns:
        str: Detailed segmentation analysis of rust-infected areas with severity assessment.
    """
    if not os.path.exists(image_path):
        error_msg = f"Image file not found at path: {image_path}"
        logger.error(error_msg)
        return error_msg

    try:
        logger.info(f"Performing rust segmentation analysis: {image_path}")
        
        # Prepare the file for upload
        with open(image_path, 'rb') as image_file:
            files = {
                'file': (os.path.basename(image_path), image_file, 'image/jpeg')
            }
            
            # Set parameters for segmentation
            data = {
                'patch_size': 224,
                'overlap': 32,
                'return_format': 'base64',
                'confidence_threshold': 0.5
            }
            
            logger.info(f"Sending image to segmentation endpoint: {SEGMENTATION_ENDPOINT}")
            
            # Make request to segmentation endpoint
            response = requests.post(SEGMENTATION_ENDPOINT, files=files, data=data, timeout=300)
            
            if response.status_code != 200:
                error_msg = f"Segmentation API request failed with status code: {response.status_code}"
                logger.error(error_msg)
                return error_msg
            
            # Parse the JSON response
            result = response.json()
            
            if not result.get('success', False):
                error_msg = "Segmentation failed on server side"
                logger.error(error_msg)
                return error_msg
            
            # Get the base64 encoded mask and statistics
            mask_base64 = result['image_base64']
            stats = result.get('statistics', {})
            
            logger.info(f"Received segmentation mask and statistics: {stats}")
            
            # Decode the base64 mask
            mask_bytes = base64.b64decode(mask_base64)
            mask_image = Image.open(io.BytesIO(mask_bytes)).convert('RGBA')
            
            # Load the original image
            original_image = Image.open(image_path).convert('RGB')
            
            # Resize mask to match original image if needed
            if mask_image.size != original_image.size:
                mask_image = mask_image.resize(original_image.size, Image.Resampling.NEAREST)
            
            # Generate unique filename based on original image
            base_filename = os.path.splitext(os.path.basename(image_path))[0]
            mask_filename = f"{base_filename}_rust_mask.png"
            overlay_filename = f"{base_filename}_rust_overlay.png"
            
            # Save the segmentation mask
            mask_path = os.path.join(DOWNLOADS_FOLDER, mask_filename)
            mask_image.save(mask_path)
            
            # Create overlay image
            overlay_image = create_overlay(original_image, mask_image)
            overlay_path = os.path.join(DOWNLOADS_FOLDER, overlay_filename)
            overlay_image.save(overlay_path)
            
            # Calculate statistics from the mask if not provided by API
            if not stats:
                stats = calculate_rust_statistics(mask_image, original_image)
            
            # Determine severity level using modified Cobb scale
            rust_percentage = stats.get('rust_percentage', 0)
            severity_level = get_cobb_scale_severity(rust_percentage)
            
            formatted_response = f"""
Rust Segmentation Analysis Results:

Original Image: {image_path}
Segmentation Mask: {mask_path}
Overlay Image: {overlay_path}

Analysis Statistics:
- Total Image Area: {stats.get('total_pixels', 'N/A')} pixels
- Rust-Affected Area: {rust_percentage:.2f}%
- Cobb Scale Rating: {severity_level['scale']}
- Severity Level: {severity_level['level']}
- Processing Time: {stats.get('processing_time', 'N/A')} seconds

Detailed Metrics:
- Infected Pixels: {stats.get('infected_pixels', 'N/A')}
- Healthy Pixels: {stats.get('healthy_pixels', 'N/A')}
- Background Pixels: {stats.get('background_pixels', 'N/A')}

Modified Cobb Scale Assessment:
- Trace: Very small amount, difficult to estimate (<5%)
- 5%: Light infection, early intervention recommended
- 10%: Moderate infection developing, treatment recommended  
- 20%: Significant infection, immediate treatment required
- 40%: Heavy infection, urgent treatment needed
- 60%: Very heavy infection, emergency intervention required
- 80-100%: Extremely severe, crop loss imminent

Current Assessment: {severity_level['description']}

Output Files:
1. Segmentation mask saved to: {mask_path}
2. Overlay visualization saved to: {overlay_path}

Next Steps:
1. Use rust_treatment_tool for specific treatment recommendations
2. Monitor weather conditions that favor rust development
3. Consider fungicide application timing based on Cobb scale severity
4. Document severity using standardized cereal rust assessment protocols
            """
            
            logger.info(f"Segmentation analysis completed: {severity_level} severity")
            return formatted_response.strip()

    except requests.exceptions.RequestException as e:
        error_msg = f"Network error while calling segmentation API: {str(e)}"
        logger.error(error_msg)
        return error_msg
    except Exception as e:
        error_msg = f"Error while processing rust segmentation: {str(e)}"
        logger.error(error_msg)
        return error_msg


def create_overlay(original_image: Image.Image, mask_image: Image.Image) -> Image.Image:
    """
    Create an overlay image by blending the original image with the rust mask.
    
    Args:
        original_image: The original wheat plant image
        mask_image: The rust segmentation mask
        
    Returns:
        PIL Image with overlay visualization
    """
    # Convert original to RGBA
    original_rgba = original_image.convert('RGBA')
    
    # Create a red overlay for rust areas
    red_overlay = Image.new('RGBA', original_image.size, (255, 0, 0, 0))
    
    # Convert mask to grayscale to get rust areas
    mask_gray = mask_image.convert('L')
    
    # Create red overlay where mask is bright (rust detected)
    overlay_data = []
    mask_data = list(mask_gray.getdata())
    
    for pixel_value in mask_data:
        if pixel_value > 128:  # Rust detected
            overlay_data.append((255, 0, 0, 100))  # Semi-transparent red
        else:
            overlay_data.append((0, 0, 0, 0))  # Transparent
    
    red_overlay.putdata(overlay_data)
    
    # Blend the images
    overlay_result = Image.alpha_composite(original_rgba, red_overlay)
    
    return overlay_result.convert('RGB')


def get_cobb_scale_severity(rust_input) -> dict:
    """
    Determine Cobb scale severity and a heuristic field-response letter.

    Accepts either a float (rust percentage) or the full statistics dictionary returned
    by `calculate_rust_statistics`. Returns a dictionary with keys:
      - level: human-readable severity band
      - scale: Cobb scale string (Trace / 5% / 10% / ...)
      - description: human-readable description
      - field_response: one of O, R, MR, M, MS, S (or 'Unknown')
      - combined_label: e.g. 'tR', '5MR', '60S'
      - confidence: float 0..1 representing confidence in the field_response

    Notes: this is a heuristic mapping using whatever stats are present. If only a
    rust percentage is provided, field_response will be set to 'Unknown' and
    confidence will be low.
    """
    # Normalize input to stats dict
    if isinstance(rust_input, dict):
        stats = rust_input
        rust_percentage = float(stats.get('rust_percentage', 0.0))
    else:
        rust_percentage = float(rust_input)
        stats = {}

    # Base Cobb scale mapping (same buckets used previously)
    if rust_percentage == 0:
        level = "HEALTHY"
        scale = "0%"
        description = "No rust infection detected."
    elif rust_percentage < 5:
        level = "TRACE"
        scale = "Trace"
        description = "Very small amount of rust present (<5%)."
    elif rust_percentage < 10:
        level = "VERY LOW"
        scale = "5%"
        description = "About 5% of leaf area affected."
    elif rust_percentage < 20:
        level = "LOW"
        scale = "10%"
        description = "About 10% of leaf area affected."
    elif rust_percentage < 40:
        level = "MODERATE"
        scale = "20%"
        description = "About 20% of leaf area affected."
    elif rust_percentage < 60:
        level = "HIGH"
        scale = "40%"
        description = "About 40% of leaf area affected."
    elif rust_percentage < 80:
        level = "VERY HIGH"
        scale = "60%"
        description = "About 60% of leaf area affected."
    else:
        level = "SEVERE"
        scale = "80-100%"
        description = "80-100% of leaf area affected."

    # Heuristic field-response mapping using available stats
    field_response = 'Unknown'
    confidence = 0.25  # default low confidence when only percentage is available

    # Prefer lesion/colour stats when available
    lesion_count = stats.get('lesion_count')
    mean_lesion_pct = stats.get('mean_lesion_area_pct')
    median_lesion_pct = stats.get('median_lesion_area_pct')
    largest_lesion_pct = stats.get('largest_lesion_area_pct')
    ring_chlorosis = stats.get('ring_chlorosis_ratio')
    ring_necrosis = stats.get('ring_necrosis_ratio')
    pustule_density = stats.get('pustule_density_estimate')

    if rust_percentage == 0:
        field_response = 'O'
        confidence = 0.9
    elif lesion_count is None:
        # Not enough lesion-level info — fallback
        if rust_percentage < 5:
            field_response = 'MR'  # conservative: moderately resistant
            confidence = 0.35
        elif rust_percentage < 20:
            field_response = 'M'
            confidence = 0.35
        else:
            field_response = 'MS' if rust_percentage < 60 else 'S'
            confidence = 0.35
    else:
        # Use lesion-level cues to pick a field response
        # Rule order: detect Resistant (R) first — necrosis/chlorosis dominant, few uredia
        if (ring_necrosis is not None and ring_necrosis >= 0.4) and (pustule_density is None or pustule_density < 0.2):
            field_response = 'R'
            confidence = 0.8
        # Moderately Resistant: small lesions, surrounding chlorosis/necrosis
        elif mean_lesion_pct is not None and mean_lesion_pct < 0.05 and (ring_chlorosis or 0) >= 0.2:
            field_response = 'MR'
            confidence = 0.7
        # Susceptible: large lesions, little chlorosis/necrosis
        elif mean_lesion_pct is not None and mean_lesion_pct > 0.5 and (ring_chlorosis or 0) < 0.15:
            field_response = 'S'
            confidence = 0.8
        # Moderately Susceptible: medium lesions, some chlorosis
        elif mean_lesion_pct is not None and 0.05 <= mean_lesion_pct <= 0.5 and (ring_chlorosis or 0) >= 0.1:
            field_response = 'MS'
            confidence = 0.7
        # Intermediate: mixed lesion sizes and mixed reactions
        else:
            field_response = 'M'
            confidence = 0.5

    # Build combined_label: use shorthand 't' for Trace
    if scale == 'Trace':
        combined = f"t{field_response}"
    else:
        # remove % or range suffix from scale for compact notation
        scale_label = scale.replace('%', '')
        combined = f"{scale_label}{field_response}"

    return {
        'level': level,
        'scale': scale,
        'description': description,
        'field_response': field_response,
        'combined_label': combined,
        'confidence': round(float(confidence), 2)
    }


def calculate_rust_statistics(mask_image: Image.Image, original_image: Image.Image) -> dict:
    """
    Calculate rust statistics from the segmentation mask.
    
    Args:
        mask_image: The rust segmentation mask
        original_image: The original image
        
    Returns:
        Dictionary with rust statistics
    """
    # Convert mask to grayscale for analysis
    mask_gray = mask_image.convert('L')
    mask_array = np.array(mask_gray)
    
    # Count pixels
    total_pixels = mask_array.size
    infected_pixels = np.sum(mask_array > 128)  # Bright pixels indicate rust
    healthy_pixels = np.sum((mask_array > 64) & (mask_array <= 128))  # Mid-level pixels
    background_pixels = total_pixels - infected_pixels - healthy_pixels
    
    # Calculate percentages
    rust_percentage = (infected_pixels / total_pixels) * 100 if total_pixels > 0 else 0
    
    return {
        'total_pixels': total_pixels,
        'infected_pixels': infected_pixels,
        'healthy_pixels': healthy_pixels,
        'background_pixels': background_pixels,
        'rust_percentage': rust_percentage,
        'processing_time': 'N/A'  # Would be provided by API
    }