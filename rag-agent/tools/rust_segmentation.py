from langchain_core.tools import tool
from typing import List, Optional
import logging
import os
import json
import requests
import base64
from PIL import Image, ImageDraw, ImageChops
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
            response = requests.post(SEGMENTATION_ENDPOINT, files=files, data=data, timeout=60)
            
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


def get_cobb_scale_severity(rust_percentage: float) -> dict:
    """
    Determine severity level based on the modified Cobb scale for wheat rust assessment.
    
    Based on Loegering's detailed outlines for recording stripe, stem and leaf rust
    intensities in cereals. Uses intervals: Trace, 5, 10, 20, 40, 60, 100 percent infection.
    
    Args:
        rust_percentage: Percentage of rust infection on the plants
        
    Returns:
        Dictionary with severity level, scale value, and description
    """
    if rust_percentage == 0:
        return {
            "level": "HEALTHY", 
            "scale": "0%",
            "description": "No rust infection detected."
        }
    elif rust_percentage < 5:
        return {
            "level": "TRACE", 
            "scale": "Trace",
            "description": "Very small amount of rust present, difficult to estimate accurately but less than 5%."
        }
    elif rust_percentage < 10:
        return {
            "level": "VERY LOW", 
            "scale": "5%",
            "description": "About 5% of leaf area affected. Light infection, early intervention recommended."
        }
    elif rust_percentage < 20:
        return {
            "level": "LOW", 
            "scale": "10%",
            "description": "About 10% of leaf area affected. Moderate infection developing, treatment recommended."
        }
    elif rust_percentage < 40:
        return {
            "level": "MODERATE", 
            "scale": "20%",
            "description": "About 20% of leaf area affected. Significant infection, immediate treatment required."
        }
    elif rust_percentage < 60:
        return {
            "level": "HIGH", 
            "scale": "40%",
            "description": "About 40% of leaf area affected. Heavy infection, urgent treatment needed."
        }
    elif rust_percentage < 80:
        return {
            "level": "VERY HIGH", 
            "scale": "60%",
            "description": "About 60% of leaf area affected. Very heavy infection, emergency intervention required."
        }
    else:
        return {
            "level": "SEVERE", 
            "scale": "80-100%",
            "description": "80-100% of leaf area affected. Extremely severe infection, crop loss imminent without immediate action."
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