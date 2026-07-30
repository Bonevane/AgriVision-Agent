/// Modified Cobb scale severity + heuristic field-response rating, ported
/// from the desktop agent's `tools/rust_segmentation.py::get_cobb_scale_severity()`.
///
/// The desktop version also accepts lesion-level stats (ring chlorosis/
/// necrosis ratios, pustule density) from its PIL-based mask analysis to
/// pick a more confident field response. Our mobile pipeline only produces
/// a rust-area percentage (no per-lesion stats), so this only ports the
/// desktop function's own fallback branch — the same one desktop falls back
/// to whenever those stats aren't available.
class CobbScaleSeverity {
  final String level;
  final String scale;
  final String description;
  final String fieldResponse;
  final String combinedLabel;
  final double confidence;

  const CobbScaleSeverity({
    required this.level,
    required this.scale,
    required this.description,
    required this.fieldResponse,
    required this.combinedLabel,
    required this.confidence,
  });

  factory CobbScaleSeverity.fromRustPercentage(double rustPercentage) {
    final String level;
    final String scale;
    final String description;
    if (rustPercentage == 0) {
      level = 'HEALTHY';
      scale = '0%';
      description = 'No rust infection detected.';
    } else if (rustPercentage < 5) {
      level = 'TRACE';
      scale = 'Trace';
      description = 'Very small amount of rust present (<5%).';
    } else if (rustPercentage < 10) {
      level = 'VERY LOW';
      scale = '5%';
      description = 'About 5% of leaf area affected.';
    } else if (rustPercentage < 20) {
      level = 'LOW';
      scale = '10%';
      description = 'About 10% of leaf area affected.';
    } else if (rustPercentage < 40) {
      level = 'MODERATE';
      scale = '20%';
      description = 'About 20% of leaf area affected.';
    } else if (rustPercentage < 60) {
      level = 'HIGH';
      scale = '40%';
      description = 'About 40% of leaf area affected.';
    } else if (rustPercentage < 80) {
      level = 'VERY HIGH';
      scale = '60%';
      description = 'About 60% of leaf area affected.';
    } else {
      level = 'SEVERE';
      scale = '80-100%';
      description = '80-100% of leaf area affected.';
    }

    // Fallback field-response mapping (no lesion-level stats available).
    final String fieldResponse;
    final double confidence;
    if (rustPercentage == 0) {
      fieldResponse = 'O';
      confidence = 0.9;
    } else if (rustPercentage < 5) {
      fieldResponse = 'MR'; // conservative: moderately resistant
      confidence = 0.35;
    } else if (rustPercentage < 20) {
      fieldResponse = 'M';
      confidence = 0.35;
    } else {
      fieldResponse = rustPercentage < 60 ? 'MS' : 'S';
      confidence = 0.35;
    }

    final combinedLabel = scale == 'Trace'
        ? 't$fieldResponse'
        : '${scale.replaceAll('%', '')}$fieldResponse';

    return CobbScaleSeverity(
      level: level,
      scale: scale,
      description: description,
      fieldResponse: fieldResponse,
      combinedLabel: combinedLabel,
      confidence: double.parse(confidence.toStringAsFixed(2)),
    );
  }
}
