import requests
import os
import json
import time

url_classify = "http://localhost:8001/classify"
url_segment = "http://localhost:8001/segment"
image_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "rag-agent", "wheat.jpg")

if not os.path.exists(image_path):
    print(f"Error: Test image not found at {image_path}")
    exit(1)

# Check health endpoint first
print("Checking health endpoint...")
for _ in range(10):
    try:
        health_resp = requests.get("http://localhost:8001/health")
        if health_resp.status_code == 200:
            print("Server is healthy!")
            print(json.dumps(health_resp.json(), indent=2))
            break
    except Exception:
        print("Waiting for server to start...")
        time.sleep(3)
else:
    print("Server failed to start")
    exit(1)

# Classify
print(f"\nSending classify request with image {image_path}...")
with open(image_path, "rb") as f:
    files = {"file": (os.path.basename(image_path), f, "image/jpeg")}
    data = {
        "patch_size": 224,
        "overlap": 32,
        "confidence_threshold": 0.5
    }
    response = requests.post(url_classify, files=files, data=data)
    print("Classify Status Code:", response.status_code)
    if response.status_code == 200:
        print("Classify Success!")
        print(json.dumps(response.json(), indent=2))
    else:
        print("Error:", response.text)

# Segment
print(f"\nSending segment request with image {image_path}...")
with open(image_path, "rb") as f:
    files = {"file": (os.path.basename(image_path), f, "image/jpeg")}
    data = {
        "patch_size": 224,
        "overlap": 32,
        "return_format": "base64",
        "confidence_threshold": 0.5
    }
    response = requests.post(url_segment, files=files, data=data)
    print("Segment Status Code:", response.status_code)
    if response.status_code == 200:
        res_data = response.json()
        print("Segment Success!")
        print("Statistics:")
        print(json.dumps(res_data.get("statistics"), indent=2))
        print("Received base64 image mask of length:", len(res_data.get("image_base64", "")))
    else:
        print("Error:", response.text)
