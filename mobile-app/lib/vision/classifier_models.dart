import 'rust_classifier.dart';

/// The main ViT-base classifier plus the lightweight replacement candidate
/// evaluated in Lightweight-Models/classification/RESULTS.md against the
/// paper's Table 3 protocol. Numbers below are each variant's quantized-ONNX
/// (mobile) form at NATIVE resolution -- the app's own Table 3 protocol,
/// matching classification/RESULTS.md and Status.md's Table 3 section. Not
/// the app's actual default 2000px-downscaled operating point (Status.md's
/// resolution-cost findings apply equally to both variants; no per-variant
/// 2000px number has been measured for ViT-Tiny yet).
enum ClassifierModelId { vitBase, vitTiny }

class ClassifierModelInfo {
  final ClassifierModelId id;
  final String displayName;
  final String description;
  final double paramsM;
  final double f1;

  const ClassifierModelInfo({
    required this.id,
    required this.displayName,
    required this.description,
    required this.paramsM,
    required this.f1,
  });
}

const classifierModels = <ClassifierModelInfo>[
  ClassifierModelInfo(
    id: ClassifierModelId.vitBase,
    displayName: 'ViT-Base (main)',
    description: 'google/vit-base-patch16-224, fine-tuned. Highest accuracy, heaviest.',
    paramsM: 85.80,
    f1: 0.803,
  ),
  ClassifierModelInfo(
    id: ClassifierModelId.vitTiny,
    displayName: 'ViT-Tiny',
    description: 'Same architecture family, ~15.5x fewer params. Best of 8 lightweight candidates.',
    paramsM: 5.52,
    f1: 0.752,
  ),
];

ClassifierModelInfo classifierModelInfo(ClassifierModelId id) =>
    classifierModels.firstWhere((m) => m.id == id);

/// Builds the (unloaded) classifier for [id]. Caller must still call
/// load()/dispose() -- matches createSegmenter's lifecycle.
///
/// Both variants share mean=std=[0.5,0.5,0.5]: ViT-base's HF
/// ViTImageProcessor (google/vit-base-patch16-224) and ViT-Tiny's timm
/// resolve_data_config both resolve to these constants (verified directly,
/// Aug 2026 session) -- NOT the ImageNet stats RustClassifier used to
/// hardcode, which was a real bug affecting the shipped ViT-base classifier
/// specifically (see RustClassifier's own class doc for the full account).
RustClassifier createClassifier(ClassifierModelId id) {
  switch (id) {
    case ClassifierModelId.vitBase:
      return RustClassifier(
        assetPath: 'assets/models/vit_model_quantized_mobile.onnx',
        mean: const [0.5, 0.5, 0.5],
        std: const [0.5, 0.5, 0.5],
      );
    case ClassifierModelId.vitTiny:
      return RustClassifier(
        assetPath: 'assets/models/vit_tiny_quantized_mobile.onnx',
        mean: const [0.5, 0.5, 0.5],
        std: const [0.5, 0.5, 0.5],
      );
  }
}
