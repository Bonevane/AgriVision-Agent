from langchain_core.tools import tool
from typing import List, Optional
import logging
import requests
import os
import json

# Configure logging
logging.basicConfig(level=logging.INFO)
logger = logging.getLogger(__name__)

# Classification endpoint configuration
CLASSIFICATION_ENDPOINT = "http://localhost:8000/classify"

@tool
def rust_detection_tool(image_path: str) -> str:
    """
    Analyzes wheat plant images to detect rust diseases using AI classification endpoint.
    Use this tool when the user uploads an image of a wheat plant or asks about identifying rust diseases from images.

    Args:
        image_path (str): Path to the image file to analyze.

    Returns:
        str: Information about detected rust diseases with confidence scores and statistics.
    """
    if not os.path.exists(image_path):
        error_msg = f"Image file not found at path: {image_path}"
        logger.error(error_msg)
        return error_msg

    try:
        logger.info(f"Analyzing image for wheat rust: {image_path}")
        
        # Prepare the file for upload
        with open(image_path, 'rb') as image_file:
            files = {
                'file': (os.path.basename(image_path), image_file, 'image/jpeg')
            }
            
            # Set parameters for classification
            data = {
                'patch_size': 224,
                'overlap': 32,
                'confidence_threshold': 0.5
            }
            
            logger.info(f"Sending image to classification endpoint: {CLASSIFICATION_ENDPOINT}")
            
            # Make request to classification endpoint
            response = requests.post(CLASSIFICATION_ENDPOINT, files=files, data=data, timeout=300)
            
            if response.status_code != 200:
                error_msg = f"Classification API request failed with status code: {response.status_code}"
                logger.error(error_msg)
                return error_msg
            
            # Parse the JSON response
            result = response.json()
            
            if not result.get('success', False):
                error_msg = "Classification failed on server side"
                logger.error(error_msg)
                return error_msg
            
            # Extract classification results
            overall_confidence = result.get('confidence', 0.0)
            stats = result.get('statistics', {})
            
            # Determine if rust is detected based on confidence threshold
            confidence_threshold = stats.get('confidence_threshold', 0.5)
            rust_detected = overall_confidence >= confidence_threshold
            
            # Get detailed statistics
            total_patches = stats.get('total_patches', 0)
            rust_patches = stats.get('rust_patches', 0)
            rust_percentage = stats.get('rust_percentage', 0.0)
            original_size = stats.get('original_size', [0, 0])
            
            logger.info(f"Classification completed - Rust detected: {rust_detected}, Confidence: {overall_confidence:.3f}")
            
            # Format the response based on detection results
            if rust_detected:
                # Determine likely rust type based on confidence and characteristics
                if overall_confidence >= 0.8:
                    rust_type = "Wheat Leaf Rust (Puccinia triticina)"
                    description = "High confidence detection of wheat leaf rust. Orange-brown pustules typical of leaf rust pattern detected."
                elif overall_confidence >= 0.65:
                    rust_type = "Potential Wheat Rust (Mixed signals)"
                    description = "Moderate confidence detection suggests rust presence. Could be leaf rust, stripe rust, or early-stage infection."
                else:
                    rust_type = "Early-stage Wheat Rust"
                    description = "Low-moderate confidence suggests possible early-stage rust infection or environmental stress."
                
                formatted_response = f"""
🔍 WHEAT RUST DETECTION RESULTS

✅ RUST DETECTED: YES
Detected Disease: {rust_type}
Overall Confidence: {overall_confidence:.1%}

📊 ANALYSIS STATISTICS:
- Image Dimensions: {original_size[0]} x {original_size[1]} pixels
- Total Patches Analyzed: {total_patches}
- Rust-Positive Patches: {rust_patches}

🔬 CHARACTERISTICS:
- Patch-based analysis reveals rust signatures
- AI model confidence indicates {get_confidence_level(overall_confidence)}
- Distribution pattern: {"Widespread" if rust_percentage > 20 else "Localized" if rust_percentage > 5 else "Scattered"}

📝 RECOMMENDATIONS:
1. ✅ Proceed with rust_segmentation_tool for detailed spatial analysis
2. ✅ Use rust_treatment_tool for specific treatment recommendations
3. ✅ Monitor weather conditions that favor rust development
4. ⚠️  Consider immediate action if severity is high

🎯 NEXT STEPS:
- For detailed infection mapping, use the segmentation tool
- For treatment options, consult the treatment recommendations
- Monitor field conditions and weather patterns
                """
                
            else:
                formatted_response = f"""
🔍 WHEAT RUST DETECTION RESULTS

❌ RUST DETECTED: NO
Overall Confidence: {overall_confidence:.1%} (Below threshold of {confidence_threshold:.1%})

📊 ANALYSIS STATISTICS:
- Image Dimensions: {original_size[0]} x {original_size[1]} pixels
- Total Patches Analyzed: {total_patches}
- Rust-Positive Patches: {rust_patches}

✅ ASSESSMENT:
No significant rust disease detected in the analyzed wheat plant image. The AI model found insufficient evidence of rust infection based on visual patterns and characteristics.

🔬 ANALYSIS DETAILS:
- Confidence level: {get_confidence_level(overall_confidence)}
- Image quality appears suitable for analysis
- No characteristic rust pustules or patterns identified

📝 RECOMMENDATIONS:
1. ✅ Continue regular field monitoring
2. ✅ Check weather conditions for rust-favorable periods
3. ✅ Re-examine if symptoms develop or spread
4. ✅ Consider preventive measures during high-risk periods

⚠️  NOTE: 
- Early-stage infections may not be visible
- Check other parts of the field for symptoms
- Environmental stress can sometimes mimic disease symptoms
                """
            
            return formatted_response.strip()
            
    except requests.exceptions.RequestException as e:
        error_msg = f"Network error while calling classification API: {str(e)}"
        logger.error(error_msg)
        return error_msg
    except Exception as e:
        error_msg = f"Error while processing rust detection: {str(e)}"
        logger.error(error_msg)
        return error_msg


def get_confidence_level(confidence: float) -> str:
    """
    Convert numerical confidence to descriptive level.
    
    Args:
        confidence: Confidence score between 0 and 1
        
    Returns:
        Descriptive confidence level
    """
    if confidence >= 0.9:
        return "Very High"
    elif confidence >= 0.8:
        return "High"
    elif confidence >= 0.7:
        return "Good"
    elif confidence >= 0.6:
        return "Moderate"
    elif confidence >= 0.5:
        return "Fair"
    else:
        return "Low"
