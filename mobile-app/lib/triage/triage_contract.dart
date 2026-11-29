import 'dart:convert';
import 'dart:math';

/// The files the triage model ships with (triage-model/README.md, "Deliverable
/// contract"), parsed into plain Dart, plus the routing decision. Nothing in
/// here touches ONNX Runtime, so it is unit-tested directly against the
/// bundled files.

enum TriageRoute { rustPipeline, adviceCard, reject }

TriageRoute _parseRoute(String s) => switch (s) {
      'rust_pipeline' => TriageRoute.rustPipeline,
      'advice_card' => TriageRoute.adviceCard,
      'reject' => TriageRoute.reject,
      _ => throw FormatException('Unknown triage route "$s"'),
    };

/// One entry of labels.json.
class TriageLabel {
  final int index;
  final String id;
  final String crop;
  final String condition;
  final String en;
  final String ur;
  final TriageRoute route;

  const TriageLabel({
    required this.index,
    required this.id,
    required this.crop,
    required this.condition,
    required this.en,
    required this.ur,
    required this.route,
  });

  factory TriageLabel.fromJson(Map<String, dynamic> j) => TriageLabel(
        index: j['index'] as int,
        id: j['id'] as String,
        crop: j['crop'] as String,
        condition: j['condition'] as String,
        en: j['en'] as String,
        ur: j['ur'] as String,
        route: _parseRoute(j['route'] as String),
      );

  bool get isHealthy => condition == 'healthy';
}

/// triage_preprocess.json: how to turn a photo into the model's input.
class TriagePreprocess {
  final String inputName;
  final String outputName;
  final int width;
  final int height;
  final List<double> mean;
  final List<double> std;
  final double retakeThreshold;
  final bool dummy;

  const TriagePreprocess({
    required this.inputName,
    required this.outputName,
    required this.width,
    required this.height,
    required this.mean,
    required this.std,
    required this.retakeThreshold,
    this.dummy = false,
  });

  factory TriagePreprocess.fromJson(Map<String, dynamic> j) {
    List<double> three(String key) {
      final v = (j[key] as List).map((e) => (e as num).toDouble()).toList();
      if (v.length != 3) throw FormatException('$key must have 3 values');
      return v;
    }

    final layout = j['layout'] ?? 'NCHW';
    final color = j['color'] ?? 'RGB';
    if (layout != 'NCHW' || color != 'RGB') {
      throw FormatException('Only NCHW RGB input is supported (got $layout $color)');
    }
    return TriagePreprocess(
      inputName: j['input_name'] as String? ?? 'pixel_values',
      outputName: j['output_name'] as String? ?? 'logits',
      width: j['width'] as int? ?? 224,
      height: j['height'] as int? ?? 224,
      mean: three('mean'),
      std: three('std'),
      retakeThreshold: (j['retake_threshold'] as num).toDouble(),
      dummy: j['dummy'] as bool? ?? false,
    );
  }
}

/// One entry of advice.json. Empty strings mean "not written yet".
class TriageAdvice {
  final String en;
  final String ur;
  final String checkedBy;

  const TriageAdvice({this.en = '', this.ur = '', this.checkedBy = ''});

  factory TriageAdvice.fromJson(Map<String, dynamic> j) => TriageAdvice(
        en: j['en'] as String? ?? '',
        ur: j['ur'] as String? ?? '',
        checkedBy: j['checked_by'] as String? ?? '',
      );

  bool get isWritten => en.isNotEmpty;
}

/// What the app does with a photo.
enum TriageAction {
  /// Wheat stripe rust: run segmentation + Cobb severity + rust rules.
  runRustPipeline,

  /// Another crop or problem: show its name and short advice.
  showAdvice,

  /// Not a crop leaf, or the model isn't sure: ask for a better photo.
  retake,
}

class TriageResult {
  final TriageLabel top;
  final double confidence;

  /// All classes, most likely first.
  final List<({TriageLabel label, double prob})> ranked;
  final TriageAction action;

  /// Advice for [top] when [action] is [TriageAction.showAdvice] and some was written.
  final TriageAdvice? advice;

  /// True when the bundled model is the untrained placeholder.
  final bool fromDummyModel;

  const TriageResult({
    required this.top,
    required this.confidence,
    required this.ranked,
    required this.action,
    this.advice,
    this.fromDummyModel = false,
  });

  /// Why the app asks for a retake, for the UI.
  bool get isUnsure => action == TriageAction.retake && top.route != TriageRoute.reject;
}

/// labels + preprocess + advice, loaded together and checked against each other.
class TriageContract {
  final List<TriageLabel> labels;
  final TriagePreprocess preprocess;
  final Map<String, TriageAdvice> advice;

  TriageContract({required this.labels, required this.preprocess, required this.advice}) {
    for (var i = 0; i < labels.length; i++) {
      if (labels[i].index != i) {
        throw FormatException('labels.json entry $i has index ${labels[i].index}');
      }
    }
    if (!labels.any((l) => l.route == TriageRoute.rustPipeline)) {
      throw const FormatException('labels.json has no rust_pipeline class');
    }
  }

  factory TriageContract.parse({
    required String labelsJson,
    required String preprocessJson,
    String? adviceJson,
  }) {
    final labels = (jsonDecode(labelsJson) as List)
        .map((e) => TriageLabel.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    final preprocess = TriagePreprocess.fromJson(jsonDecode(preprocessJson) as Map<String, dynamic>);
    final advice = <String, TriageAdvice>{};
    if (adviceJson != null && adviceJson.trim().isNotEmpty) {
      (jsonDecode(adviceJson) as Map<String, dynamic>).forEach((k, v) {
        advice[k] = TriageAdvice.fromJson(v as Map<String, dynamic>);
      });
    }
    return TriageContract(labels: labels, preprocess: preprocess, advice: advice);
  }

  int get numClasses => labels.length;

  /// Turns one image's logits into a routing decision.
  ///
  /// The retake threshold is picked on validation by triage-model/evaluate.py:
  /// below it the model is too often wrong, so asking for a better photo beats
  /// guessing.
  TriageResult decide(List<double> logits) {
    if (logits.length != labels.length) {
      throw ArgumentError('Model gave ${logits.length} logits for ${labels.length} labels');
    }
    final probs = softmax(logits);
    final order = List<int>.generate(probs.length, (i) => i)
      ..sort((a, b) => probs[b].compareTo(probs[a]));
    final ranked = [for (final i in order) (label: labels[i], prob: probs[i])];
    final top = ranked.first;

    final TriageAction action;
    if (top.prob < preprocess.retakeThreshold || top.label.route == TriageRoute.reject) {
      action = TriageAction.retake;
    } else if (top.label.route == TriageRoute.rustPipeline) {
      action = TriageAction.runRustPipeline;
    } else {
      action = TriageAction.showAdvice;
    }

    final a = advice[top.label.id];
    return TriageResult(
      top: top.label,
      confidence: top.prob,
      ranked: ranked,
      action: action,
      advice: action == TriageAction.showAdvice && a != null && a.isWritten ? a : null,
      fromDummyModel: preprocess.dummy,
    );
  }
}

List<double> softmax(List<double> logits) {
  final m = logits.reduce(max);
  final e = logits.map((l) => exp(l - m)).toList();
  final s = e.reduce((a, b) => a + b);
  return e.map((x) => x / s).toList();
}
