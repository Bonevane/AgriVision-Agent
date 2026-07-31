# 2000px-downscale robustness check (Table 4 protocol)

All four lightweight candidates, fp32 and quantized ONNX, evaluated twice:
native resolution (already recorded in Status.md) and with production's
`resize_image_max_dim(2000)` + LANCZOS applied before patching (same
verified scaling math as `server_onnx.py`/`eval_table4_rdm.py`, ported into
each `eval_*.py` script as `--downscale-max-dim 2000`). Same checkpoints,
same ViT, same everything else -- the only variable is the downscale step.
Raw logs: `eval/downscale_2000_results/*.log`.

DCFM's own retrained-pipeline number at 2000px is already recorded in
Status.md's resize-filter test (line 289, LANCZOS row): **F1=0.5455,
IoU=0.375**. Native/reference figures use the fixed constant every eval
script in this project divides by (F1=0.638, IoU=0.471, the paper's own
reported Table 4 number) -- consistent with how every "% of DCFM" figure
elsewhere in Status.md is computed, rather than this project's own
native-resolution reproduction of DCFM (a slightly different, very close
number not otherwise used as a denominator anywhere).

## Native vs 2000px, per candidate

| Model | Form | Native F1 | 2000px F1 | ΔF1 | % F1 retained | Native IoU | 2000px IoU | % IoU retained |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| PDSNets | fp32 | 0.629 | 0.513 | −0.116 | 81.6% | 0.459 | 0.345 | 75.2% |
| PDSNets | quantized | 0.628 | 0.511 | −0.117 | 81.4% | 0.458 | 0.344 | 75.1% |
| PIDNet-S | fp32 | 0.604 | 0.472 | −0.132 | 78.1% | 0.433 | 0.309 | 71.4% |
| PIDNet-S | quantized | 0.604 | 0.472 | −0.132 | 78.1% | 0.433 | 0.309 | 71.4% |
| DeepLabV3+ | fp32 | 0.618 | 0.471 | −0.147 | 76.2% | 0.447 | 0.308 | 68.9% |
| DeepLabV3+ | quantized | 0.617 | 0.474 | −0.143 | 76.8% | 0.446 | 0.310 | 69.5% |
| YOLO26-seg | fp32 | 0.546 | 0.355 | −0.191 | 65.0% | 0.376 | 0.216 | 57.4% |
| YOLO26-seg | quantized | 0.544 | 0.361 | −0.183 | 66.4% | 0.373 | 0.220 | 59.0% |
| **DCFM** (reference, already recorded) | — | 0.638 | 0.5455 | −0.093 | **85.5%** | 0.471 | 0.375 | 79.6% |

**Every lightweight candidate loses more of its accuracy to the 2000px
downscale than DCFM does.** DCFM retains 85.6% of its native F1; the best
candidate (PDSNets) retains 81.6%; the worst (YOLO26-seg) retains only 65%.
This was not visible before because each candidate's "% of DCFM" figure in
Status.md's Final Comparison table was computed at native resolution on
both sides -- a fair comparison for *that* number, but the app never runs
at native resolution, so it doesn't describe what ships.

## Same comparison, run at the resolution the app actually uses

Recomputing "% of DCFM" using DCFM's own 2000px number (0.546) instead of
its native one (0.638) as the denominator -- this is the number that
describes actual on-device behavior, since production always downscales to
2000px regardless of which segmenter is selected:

| Model | Form | 2000px F1 | % of DCFM @ 2000px | (for reference: % of DCFM @ native) |
| :--- | :--- | ---: | ---: | ---: |
| PDSNets | fp32 | 0.513 | 94.0% | 98.7% |
| PDSNets | quantized | 0.511 | 93.6% | 98.4% |
| PIDNet-S | fp32/quantized | 0.472 | 86.4% | 94.7% |
| DeepLabV3+ | fp32 | 0.471 | 86.3% | 96.9% |
| DeepLabV3+ | quantized | 0.474 | 86.8% | 96.8% |
| YOLO26-seg | fp32 | 0.355 | 65.0% | 85.6% |
| YOLO26-seg | quantized | 0.361 | 66.1% | 85.2% |

Two things change once resolution is held fixed at what the app actually
runs:

1. **PIDNet-S and DeepLabV3+ move much closer to DCFM in relative terms**
   (94.7%→86.4% and 96.9%→86.3% resp.) than the native-resolution table
   suggested, because DCFM degrades too under the same downscale -- the
   native-resolution comparison was crediting DCFM with accuracy it
   doesn't actually have on-device.
2. **PDSNets' relative standing gets slightly worse** (98.7%→94.0%),
   because DCFM's own degradation (−14.4% relative) is smaller than
   PDSNets' (−18.4% relative) -- DCFM tolerates the downscale better than
   PDSNets does, which the native-only comparison hid.
3. **YOLO26-seg is the clear outlier both ways** -- worst absolute F1,
   worst retention (65-66%), and still worst relative-to-DCFM figure at
   65-66% even after correcting the denominator.

## Quantization remains free at 2000px too

Quantized vs fp32 stayed within 0.006 F1 for every model at 2000px (same
as already established at native resolution) -- confirms quantization
isn't interacting with the downscale in any way; the two effects are
independent.

## Caveat

Total patch count at 2000px is far lower than at native resolution (a
downscaled image yields fewer non-overlapping 224px patches) -- these
numbers are pooled over a genuinely smaller pixel-level sample than the
native-resolution numbers, so their statistical noise floor is higher.
Exact patch counts are in each log's `TOTAL: N patches` line.
