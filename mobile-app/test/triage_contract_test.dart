import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:wheat_agent_mobile/triage/triage_classifier.dart';
import 'package:wheat_agent_mobile/triage/triage_contract.dart';

TriageContract _bundled() => TriageContract.parse(
      labelsJson: File('assets/triage/labels.json').readAsStringSync(),
      preprocessJson: File('assets/triage/triage_preprocess.json').readAsStringSync(),
      adviceJson: File('assets/triage/advice.json').readAsStringSync(),
    );

/// Logits that put [prob] on class [index] and spread the rest evenly.
List<double> _logitsFor(TriageContract c, String id, {double strength = 10}) {
  final i = c.labels.indexWhere((l) => l.id == id);
  return List<double>.generate(c.numClasses, (j) => j == i ? strength : 0);
}

void main() {
  group('bundled triage files', () {
    test('parse and agree with each other', () {
      final c = _bundled();
      expect(c.numClasses, greaterThan(2));
      expect(c.preprocess.inputName, 'pixel_values');
      expect(c.preprocess.outputName, 'logits');
      expect(c.labels.where((l) => l.route == TriageRoute.rustPipeline).map((l) => l.id),
          contains('wheat__yellow_rust'));
      expect(c.labels.any((l) => l.route == TriageRoute.reject), isTrue);
      for (final l in c.labels) {
        expect(l.ur, isNotEmpty, reason: '${l.id} has no Urdu name');
      }
    });

    test('the ONNX file is there', () {
      expect(File('assets/triage/triage.onnx').lengthSync(), greaterThan(1000));
    });
  });

  group('routing', () {
    final c = _bundled();

    test('confident stripe rust goes to the rust pipeline', () {
      final r = c.decide(_logitsFor(c, 'wheat__yellow_rust'));
      expect(r.action, TriageAction.runRustPipeline);
      expect(r.top.id, 'wheat__yellow_rust');
      expect(r.confidence, greaterThan(0.9));
    });

    test('confident other disease shows an advice card', () {
      final r = c.decide(_logitsFor(c, 'wheat__brown_rust'));
      expect(r.action, TriageAction.showAdvice);
      expect(r.top.crop, 'wheat');
    });

    test('not a leaf asks for a retake even when confident', () {
      final r = c.decide(_logitsFor(c, 'other__not_a_leaf'));
      expect(r.action, TriageAction.retake);
      expect(r.isUnsure, isFalse);
    });

    test('below the retake threshold asks for a retake', () {
      final flat = List<double>.filled(c.numClasses, 0);
      final r = c.decide(flat);
      expect(r.confidence, lessThan(c.preprocess.retakeThreshold));
      expect(r.action, TriageAction.retake);
      expect(r.isUnsure, isTrue);
    });

    test('ranked probabilities sum to 1, most likely first', () {
      final r = c.decide(_logitsFor(c, 'cotton__healthy', strength: 3));
      final sum = r.ranked.fold<double>(0, (s, e) => s + e.prob);
      expect(sum, closeTo(1, 1e-9));
      expect(r.ranked.first.label.id, 'cotton__healthy');
      for (var i = 1; i < r.ranked.length; i++) {
        expect(r.ranked[i - 1].prob, greaterThanOrEqualTo(r.ranked[i].prob));
      }
    });

    test('wrong logit count is an error', () {
      expect(() => c.decide([1, 2]), throwsArgumentError);
    });

    test('advice is attached only when written', () {
      final withAdvice = TriageContract(
        labels: c.labels,
        preprocess: c.preprocess,
        advice: {'wheat__brown_rust': const TriageAdvice(en: 'Spray.', ur: 'سپرے کریں')},
      );
      expect(withAdvice.decide(_logitsFor(c, 'wheat__brown_rust')).advice?.en, 'Spray.');
      expect(withAdvice.decide(_logitsFor(c, 'wheat__aphid')).advice, isNull);
    });
  });

  group('contract checks', () {
    const pre = '{"mean":[0.5,0.5,0.5],"std":[0.5,0.5,0.5],"retake_threshold":0.4}';

    test('rejects out-of-order labels', () {
      expect(
        () => TriageContract.parse(
          labelsJson: '[{"index":1,"id":"a","crop":"wheat","condition":"x","en":"a","ur":"a","route":"rust_pipeline"}]',
          preprocessJson: pre,
        ),
        throwsFormatException,
      );
    });

    test('rejects unknown routes', () {
      expect(
        () => TriageContract.parse(
          labelsJson: '[{"index":0,"id":"a","crop":"wheat","condition":"x","en":"a","ur":"a","route":"spray"}]',
          preprocessJson: pre,
        ),
        throwsFormatException,
      );
    });
  });

  test('preprocessing matches the training transform', () {
    // A 4x2 image: left half pure red, right half pure blue.
    final im = img.Image(width: 4, height: 2);
    for (var y = 0; y < 2; y++) {
      for (var x = 0; x < 4; x++) {
        im.setPixelRgb(x, y, x < 2 ? 255 : 0, 0, x < 2 ? 0 : 255);
      }
    }
    final out = triagePreprocess(TriagePreprocessRequest(
      Uint8List.fromList(img.encodePng(im)), 4, 2, const [0.5, 0.5, 0.5], const [0.5, 0.5, 0.5]));
    expect(out.length, 3 * 8);
    // Channel-major: R plane first. Red pixel -> (1 - .5)/.5 = 1, missing -> -1.
    expect(out[0], closeTo(1, 1e-6)); // R at (0,0)
    expect(out[3], closeTo(-1, 1e-6)); // R at (3,0)
    expect(out[8 + 0], closeTo(-1, 1e-6)); // G at (0,0)
    expect(out[16 + 3], closeTo(1, 1e-6)); // B at (3,0)
  });
}
