import 'rust_mask_segmenter.dart';
import 'rust_segmenter.dart';
import 'simple_mask_segmenter.dart';
import 'yolo_segmenter.dart';

/// The 5 segmentation candidates evaluated in lightweight-models against
/// DCFM's Table 4 protocol (Status.md, "Lightweight Segmentation
/// Candidates"). All numbers below are the quantized-ONNX (mobile) form's
/// measured results, since that's what's bundled here.
enum SegmentationModelId { dcfm, pdsnets, pidnetS, deeplabv3plus, yolo26seg }

class SegmentationModelInfo {
  final SegmentationModelId id;
  final String displayName;
  final String description;
  final double gflops;
  final double f1;
  final double iou;

  const SegmentationModelInfo({
    required this.id,
    required this.displayName,
    required this.description,
    required this.gflops,
    required this.f1,
    required this.iou,
  });

  double get percentOfDcfmF1 => f1 / 0.638 * 100;
}

const segmentationModels = <SegmentationModelInfo>[
  SegmentationModelInfo(
    id: SegmentationModelId.dcfm,
    displayName: 'DCFM (baseline)',
    description: 'Original paper co-saliency segmenter. Heaviest, most accurate.',
    gflops: 97.34,
    f1: 0.638,
    iou: 0.471,
  ),
  SegmentationModelInfo(
    id: SegmentationModelId.pdsnets,
    displayName: 'PDSNets',
    description: 'LinkNet + ResNet-18. Best accuracy-per-compute of the 4 lightweight candidates.',
    gflops: 4.06,
    f1: 0.628,
    iou: 0.458,
  ),
  SegmentationModelInfo(
    id: SegmentationModelId.pidnetS,
    displayName: 'PIDNet-S',
    description: 'Official PIDNet smallest variant. Lightest candidate, zero measurable quantization loss.',
    gflops: 2.23,
    f1: 0.604,
    iou: 0.433,
  ),
  SegmentationModelInfo(
    id: SegmentationModelId.deeplabv3plus,
    displayName: 'DeepLabV3+',
    description: 'ResNet-50 encoder. Highest raw accuracy of the 4 lightweight candidates, heaviest of the 4.',
    gflops: 14.13,
    f1: 0.617,
    iou: 0.446,
  ),
  SegmentationModelInfo(
    id: SegmentationModelId.yolo26seg,
    displayName: 'YOLO26-seg',
    description: 'Ultralytics instance segmentation, nano variant.',
    gflops: 9.0,
    f1: 0.544,
    iou: 0.373,
  ),
];

SegmentationModelInfo segmentationModelInfo(SegmentationModelId id) =>
    segmentationModels.firstWhere((m) => m.id == id);

/// Builds the (unloaded) segmenter for [id]. Caller must still call
/// load()/dispose() -- matches RustClassifier/RustSegmenter's existing
/// lifecycle.
RustMaskSegmenter createSegmenter(SegmentationModelId id) {
  switch (id) {
    case SegmentationModelId.dcfm:
      return RustSegmenter();
    case SegmentationModelId.pdsnets:
      return SimpleMaskSegmenter(assetPath: 'assets/models/pdsnets_quantized_mobile.onnx', outputSize: 224);
    case SegmentationModelId.pidnetS:
      return SimpleMaskSegmenter(assetPath: 'assets/models/pidnet_quantized_mobile.onnx', outputSize: 28);
    case SegmentationModelId.deeplabv3plus:
      return SimpleMaskSegmenter(assetPath: 'assets/models/deeplabv3plus_quantized_mobile.onnx', outputSize: 224);
    case SegmentationModelId.yolo26seg:
      return YoloSegmenter(assetPath: 'assets/models/yolo26seg_quantized_mobile.onnx');
  }
}
