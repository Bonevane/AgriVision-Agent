import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:wheat_agent_mobile/triage/triage_classifier.dart';
import 'package:wheat_agent_mobile/vision/scan_photo.dart';
import 'package:wheat_agent_mobile/vision/vision_worker.dart';

int _square(int x) => x * x;
int _fail(int x) => throw ArgumentError('bad $x');

void main() {
  group('VisionWorker', () {
    test('runs tasks on one isolate and passes errors back', () async {
      final w = VisionWorker(idleTimeout: const Duration(milliseconds: 50));
      addTearDown(w.shutdown);
      expect(await onVisionWorker(_square, 7, worker: w), 49);
      expect(await Future.wait([for (var i = 0; i < 20; i++) onVisionWorker(_square, i, worker: w)]),
          [for (var i = 0; i < 20; i++) i * i]);
      await expectLater(onVisionWorker(_fail, 3, worker: w), throwsA(isA<RemoteError>()));
      expect(w.isRunning, isTrue);
    });

    test('shuts down when idle and starts again on demand', () async {
      final w = VisionWorker(idleTimeout: const Duration(milliseconds: 50));
      addTearDown(w.shutdown);
      await onVisionWorker(_square, 2, worker: w);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(w.isRunning, isFalse);
      expect(await onVisionWorker(_square, 3, worker: w), 9);
    });
  });

  group('ScanPhoto', () {
    // A 300x200 photo stored rotated: EXIF orientation 6 means "turn 90°
    // clockwise to view", so the upright photo is 200x300.
    Uint8List rotatedJpeg() {
      final im = img.Image(width: 300, height: 200);
      for (var y = 0; y < 200; y++) {
        for (var x = 0; x < 300; x++) {
          im.setPixelRgb(x, y, x < 150 ? 220 : 20, 120, y < 100 ? 30 : 200);
        }
      }
      im.exif.imageIfd.orientation = 6;
      return Uint8List.fromList(img.encodeJpg(im, quality: 95));
    }

    test('triage input matches decoding the photo on its own', () async {
      final w = VisionWorker(idleTimeout: const Duration(milliseconds: 50));
      addTearDown(w.shutdown);
      final bytes = File('assets/samples/wheat2.jpg').readAsBytesSync();
      const mean = [0.485, 0.456, 0.406], std = [0.229, 0.224, 0.225];
      final alone = triagePreprocess(TriagePreprocessRequest(bytes, 224, 224, mean, std));
      final photo = ScanPhoto(bytes, worker: w);
      final shared = await photo.triageInput(224, 224, mean, std);
      expect(shared, alone);
      await photo.release();
    });

    test('decodes once for triage and the shrunk copy, upright, then lets the worker stop', () async {
      final w = VisionWorker(idleTimeout: const Duration(milliseconds: 50));
      addTearDown(w.shutdown);
      final photo = ScanPhoto(rotatedJpeg(), worker: w);
      await photo.triageInput(8, 8, const [0, 0, 0], const [1, 1, 1]);
      final small = await photo.downscaled(150);
      expect((small.originalWidth, small.originalHeight), (200, 300), reason: 'EXIF rotation applied');
      expect((small.width, small.height), (100, 150));
      expect(small.rgb.length, 100 * 150 * 3);
      await photo.release(); // nothing left to free
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(w.isRunning, isFalse);
    });

    test('the worker stays up while a photo is held', () async {
      final w = VisionWorker(idleTimeout: const Duration(milliseconds: 50));
      addTearDown(w.shutdown);
      final photo = ScanPhoto(rotatedJpeg(), worker: w);
      await photo.triageInput(8, 8, const [0, 0, 0], const [1, 1, 1]);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(w.isRunning, isTrue);
      await photo.release();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(w.isRunning, isFalse);
    });

    test('a photo that cannot be decoded fails cleanly', () async {
      final w = VisionWorker(idleTimeout: const Duration(milliseconds: 50));
      addTearDown(w.shutdown);
      final photo = ScanPhoto(Uint8List.fromList([1, 2, 3]), worker: w);
      await expectLater(photo.triageInput(8, 8, const [0, 0, 0], const [1, 1, 1]), throwsA(isA<RemoteError>()));
      await photo.release();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(w.isRunning, isFalse);
    });
  });
}
