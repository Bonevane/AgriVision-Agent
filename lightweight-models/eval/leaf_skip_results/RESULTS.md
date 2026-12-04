# Leaf-patch skipping: results

Produced by `eval/eval_leaf_skip.py` (see its docstring for the method). Mirrors the farmer app's pipeline: 2000 px, 224 px patches with 32 px overlap, ViT-Tiny + PIDNet-S quantized mobile models.

Filter cost on this Mac: 1.12 ms per patch.

## 1. Filter only, all 105 NWRD images

A ground-truth rust patch has more than 150 rust pixels in the mask (the paper's rule).

| Skip if plant pixels below | Patches skipped | Images with any skip | Ground-truth rust patches skipped |
|---|---|---|---|
| 2% | 13 / 8877 (0.1%) | 4 / 105 | 0 / 1784 |
| 5% | 21 / 8877 (0.2%) | 5 / 105 | 2 / 1784 |
| 10% | 46 / 8877 (0.5%) | 7 / 105 | 2 / 1784 |
| 20% | 112 / 8877 (1.3%) | 11 / 105 | 5 / 1784 |
| 30% | 195 / 8877 (2.2%) | 19 / 105 | 14 / 1784 |

## 2. Full pipeline, NWRD test (10 images)

Without the filter: pixel F1 0.466, 307 patches called rust, 16.1 s in the models (this Mac, 4 threads).

| Skip if plant pixels below | Patches kept | Rust calls lost | Largest severity change | Cobb band changes | Pixel F1 | Model time |
|---|---|---|---|---|---|---|
| 2% | 99.8% | 0 | 0.0 points | 0 / 10 | 0.466 | 16.0 s |
| 5% | 99.8% | 0 | 0.0 points | 0 / 10 | 0.466 | 16.0 s |
| 10% | 99.8% | 0 | 0.0 points | 0 / 10 | 0.466 | 16.2 s |
| 20% | 99.4% | 2 | 2.3 points | 0 / 10 | 0.466 | 15.9 s |
| 30% | 99.3% | 2 | 2.3 points | 0 / 10 | 0.466 | 16.0 s |
