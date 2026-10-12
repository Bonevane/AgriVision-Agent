import os
import cv2
import numpy as np
from sklearn.metrics import precision_score, recall_score, f1_score
from sklearn.metrics import jaccard_score

# Directories containing the prediction maps and ground truth masks
dir2 = '/home/tukl/Desktop/Saim/CADC (saim)/rust_cosaliency_nwrdf/masks'
dir1 = '/home/tukl/Desktop/Saim/Co-salient-feature-extraction-for-WRD/CoSODmaps/pred/NWRD'

# Check if directories exist
if not os.path.exists(dir1):
    print(f"Error: Prediction directory does not exist: {dir1}")
    exit(1)
if not os.path.exists(dir2):
    print(f"Error: Ground truth directory does not exist: {dir2}")
    exit(1)

print(f"Prediction directory: {dir1}")
print(f"Ground truth directory: {dir2}")
print(f"Files in prediction directory: {len(os.listdir(dir1))}")
print(f"Files in ground truth directory: {len(os.listdir(dir2))}")

# Initialize lists to store scores
precisions = []
recalls = []
f1_scores = []
iou_scores = []

# Helper function to find image files in a directory
def find_image_file(directory, base_name):
    """Find an image file with the given base name and common extensions"""
    if os.path.isfile(directory):
        return directory
    
    if os.path.isdir(directory):
        # Look for image files in the directory
        for ext in ['.png', '.jpg', '.jpeg', '.bmp', '.tiff', '.tif']:
            potential_file = os.path.join(directory, base_name + ext)
            if os.path.exists(potential_file):
                return potential_file
        # If no extension match, look for any image file in the directory
        for file in os.listdir(directory):
            if file.lower().endswith(('.png', '.jpg', '.jpeg', '.bmp', '.tiff', '.tif')):
                return os.path.join(directory, file)
    
    # Try with common extensions directly
    for ext in ['.png', '.jpg', '.jpeg', '.bmp', '.tiff', '.tif']:
        potential_file = directory + ext
        if os.path.exists(potential_file):
            return potential_file
    
    return None

# Loop through all files in the prediction directory
for filename in os.listdir(dir1):
    pred_path = os.path.join(dir1, filename)
    gt_path = os.path.join(dir2, filename)
    
    print(f"Checking: {filename}")
    print(f"  Pred path: {pred_path}")
    print(f"  GT path: {gt_path}")
    
    # Find actual image files
    actual_pred_path = find_image_file(pred_path, filename)
    actual_gt_path = find_image_file(gt_path, filename)
    
    if actual_pred_path is None:
        print(f"  Could not find prediction image for {filename}")
        continue
    if actual_gt_path is None:
        print(f"  Could not find ground truth image for {filename}")
        continue
    
    print(f"  Found pred: {actual_pred_path}")
    print(f"  Found GT: {actual_gt_path}")
    
    # Ensure that the file exists in both directories
    if os.path.exists(actual_pred_path) and os.path.exists(actual_gt_path):
        print(f"Processing {filename}...")
        # Load the prediction and ground truth images
        pred_img = cv2.imread(actual_pred_path, cv2.IMREAD_GRAYSCALE)
        gt_img = cv2.imread(actual_gt_path, cv2.IMREAD_GRAYSCALE)
        
        # Check if images were loaded successfully
        if pred_img is None:
            print(f"Error: Could not load prediction image: {actual_pred_path}")
            continue
        if gt_img is None:
            print(f"Error: Could not load ground truth image: {actual_gt_path}")
            continue
            
        print("prediction", pred_img.dtype, pred_img.shape)
        print("ground truth", gt_img.dtype, gt_img.shape)
        
        # Flatten the images to 1D arrays
        pred_flat = pred_img.flatten()
        gt_flat = gt_img.flatten()
        
        # Binarize the images (assuming binary segmentation masks)
        pred_flat = (pred_flat > 127).astype(np.uint8)
        gt_flat = (gt_flat > 127).astype(np.uint8)
        
        # Calculate precision, recall, and F1 score
        precision = precision_score(gt_flat, pred_flat)
        recall = recall_score(gt_flat, pred_flat)
        f1 = f1_score(gt_flat, pred_flat)
        iou = jaccard_score(gt_flat, pred_flat)
        
        # Append the scores to the lists
        precisions.append(precision)
        recalls.append(recall)
        f1_scores.append(f1)
        iou_scores.append(iou)
    else:
        print(f"Skipping {filename}: Missing prediction or ground truth file")

print(f"\nProcessed {len(precisions)} image pairs successfully")

if len(precisions) == 0:
    print("No images were processed successfully. Please check:")
    print("1. File formats (should be PNG, JPG, etc.)")
    print("2. Directory structure")
    print("3. File naming consistency between prediction and ground truth")
else:
    # Calculate average scores
    avg_precision = np.mean(precisions)
    avg_recall = np.mean(recalls)
    avg_f1_score = np.mean(f1_scores)
    avg_iou = np.mean(iou_scores)

    # Print the results
    print(f'Average Precision: {avg_precision:.4f}')
    print(f'Average Recall: {avg_recall:.4f}')
    print(f'Average F1 Score: {avg_f1_score:.4f}')
    print(f'Average iou Score: {avg_iou:.4f}')
