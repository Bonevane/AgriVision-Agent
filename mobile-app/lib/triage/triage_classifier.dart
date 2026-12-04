import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:image/image.dart' as img;

import '../vision/scan_photo.dart';
import 'triage_contract.dart';

/// Runs the triage model (Zain's `triage-model/`) on a whole photo and decides
/// where it goes: rust pipeline, advice card, or "retake photo".
///
/// The four files live in assets/triage/. To swap in a newly trained model, copy
/// triage.onnx, triage_preprocess.json, labels.json and advice.json from
/// triage-model/exports/RUN/ over them; no code change is needed.
class TriageClassifier {
  static const assetDir = 'assets/triage';

  final String dir;
  TriageClassifier({this.dir = assetDir});

  OrtSession? _session;
  TriageContract? _contract;

  bool get isLoaded => _session != null;
  TriageContract get contract => _contract ?? (throw StateError('load() first'));

  Future<void> load() async {
    _contract = TriageContract.parse(
      labelsJson: await rootBundle.loadString('$dir/labels.json'),
      preprocessJson: await rootBundle.loadString('$dir/triage_preprocess.json'),
      adviceJson: await rootBundle.loadString('$dir/advice.json'),
    );
    // useArena: false, same reason as RustClassifier: the arena never shrinks.
    _session = await OnnxRuntime().createSessionFromAsset(
      '$dir/triage.onnx',
      options: OrtSessionOptions(useArena: false),
    );
  }

  Future<void> dispose() async {
    await _session?.close();
    _session = null;
  }

  /// For one-off photos. A scan uses [classifyPhoto], which shares the
  /// decoded photo with the rust pipeline.
  Future<TriageResult> classify(Uint8List imageBytes) async {
    final photo = ScanPhoto(imageBytes);
    try {
      return await classifyPhoto(photo);
    } finally {
      await photo.release();
    }
  }

  Future<TriageResult> classifyPhoto(ScanPhoto photo) async {
    final session = _session;
    final c = _contract;
    if (session == null || c == null) throw StateError('TriageClassifier.load() must be called first');
    final p = c.preprocess;

    final input = await photo.triageInput(p.width, p.height, p.mean, p.std);
    final tensor = await OrtValue.fromList(input, [1, 3, p.height, p.width]);
    Map<String, OrtValue>? outputs;
    try {
      outputs = await session.run({p.inputName: tensor});
      final logits = (await outputs[p.outputName]!.asFlattenedList())
          .cast<num>()
          .map((e) => e.toDouble())
          .toList();
      return c.decide(logits);
    } finally {
      await tensor.dispose();
      if (outputs != null) {
        for (final v in outputs.values) {
          await v.dispose();
        }
      }
    }
  }
}

class TriagePreprocessRequest {
  final Uint8List bytes;
  final int width;
  final int height;
  final List<double> mean;
  final List<double> std;
  const TriagePreprocessRequest(this.bytes, this.width, this.height, this.mean, this.std);
}

/// Matches triage-model/triage/data.py eval_transform: EXIF rotation applied,
/// the whole photo resized (aspect not kept, no crop) to width x height, /255,
/// then (x - mean) / std, CHW. See [triageInputFrom].
Float32List triagePreprocess(TriagePreprocessRequest r) {
  final decoded = img.decodeImage(r.bytes);
  if (decoded == null) throw ArgumentError('Could not decode image bytes');
  return triageInputFrom(img.bakeOrientation(decoded), r.width, r.height, r.mean, r.std);
}
