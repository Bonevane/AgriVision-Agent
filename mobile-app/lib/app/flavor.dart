import '../vision/classifier_models.dart';
import '../vision/segmentation_models.dart';

/// Which build of the app is running. Set once by the flavour's entrypoint
/// (lib/main_research.dart or lib/main_farmer.dart) and matched by the
/// Android product flavour of the same name in android/app/build.gradle.kts.
///
/// - research: the test bench. Every classifier and segmenter is bundled and
///   switchable, plus the Benchmark tab and the RAM badge.
/// - farmer: the product. One fixed classifier + segmenter pair, no
///   research UI, and only those models are bundled (see the `flavors:` keys
///   on the assets in pubspec.yaml).
enum AppFlavor { research, farmer }

class FlavorConfig {
  final AppFlavor flavor;
  final String appTitle;

  /// Starting models. Research can switch away from these at runtime; farmer
  /// is locked to them, and they must be the ones its pubspec assets bundle.
  final ClassifierModelId classifier;
  final SegmentationModelId segmenter;

  const FlavorConfig({
    required this.flavor,
    required this.appTitle,
    required this.classifier,
    required this.segmenter,
  });

  static const research = FlavorConfig(
    flavor: AppFlavor.research,
    appTitle: 'AgriVision Research',
    classifier: ClassifierModelId.vitBase,
    segmenter: SegmentationModelId.dcfm,
  );

  /// Smallest pair from the Table 3/4 evaluations (ViT-Tiny 5.5M params,
  /// PIDNet-S 2.2 GFLOPs, ~13 MB together). Placeholder until the
  /// multi-class model from the new scope replaces the classifier.
  static const farmer = FlavorConfig(
    flavor: AppFlavor.farmer,
    appTitle: 'AgriVision',
    classifier: ClassifierModelId.vitTiny,
    segmenter: SegmentationModelId.pidnetS,
  );
}
