import requests
import os
import json
import base64

url = "http://localhost:8000/segment"
image_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "rag-agent", "wheat.jpg")

if not os.path.exists(image_path):
    print(f"Error: Test image not found at {image_path}")
    exit(1)

print(f"Sending request to {url} with image {image_path}...")
with open(image_path, "rb") as f:
    files = {"file": (os.path.basename(image_path), f, "image/jpeg")}
    data = {
        "patch_size": 224,
        "overlap": 32,
        "return_format": "base64",
        "confidence_threshold": 0.5
    }
    
    response = requests.post(url, files=files, data=data)
    print("Response Status Code:", response.status_code)
    
    if response.status_code == 200:
        res_data = response.json()
        print("Success:", res_data.get("success"))
        if "statistics" in res_data:
            print("Statistics:")
            print(json.dumps(res_data["statistics"], indent=2))
        if "image_base64" in res_data:
            print("Received base64 image mask of length:", len(res_data["image_base64"]))
    else:
        print("Response Text:", response.text)
