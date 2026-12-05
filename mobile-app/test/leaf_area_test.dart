import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/vision/rust_pipeline.dart';

void main() {
  test('the leaf colour filter matches PIL HSV as the paper oracle uses it', () {
    // fixtures/leaf_pixels.json: random and grid RGB values with PIL's verdict
    // (hue 10..75, saturation >= 46, value >= 31 on the 0-255 scale).
    final j = jsonDecode(File('test/fixtures/leaf_pixels.json').readAsStringSync()) as Map<String, dynamic>;
    final rgb = (j['rgb'] as List).cast<List>();
    final want = (j['leaf'] as List).cast<int>();
    var same = 0;
    final diffs = <String>[];
    for (var i = 0; i < rgb.length; i++) {
      final p = rgb[i].cast<int>();
      final got = isLeafPixel(p[0], p[1], p[2]) ? 1 : 0;
      if (got == want[i]) {
        same++;
      } else if (diffs.length < 5) {
        diffs.add('$p: dart $got, PIL ${want[i]}');
      }
    }
    // PIL rounds hue in fixed point; a handful of pixels sitting exactly on a
    // threshold may land on the other side.
    expect(same / rgb.length, greaterThan(0.998), reason: diffs.join('; '));
  });

  test('severity is rust as a share of the leaf, not of the patches', () {
    final r = RustPipelineResult(
        totalPatches: 20, rustPatchCount: 5, groupCount: 1, overlayPng: Uint8List(0), rustPixels: 300, leafPixels: 20000);
    expect(r.rustPercentage, closeTo(1.5, 1e-9));
    expect(r.patchSharePercent, 25);
    expect(r.rustFound, isTrue);
    final none = RustPipelineResult(
        totalPatches: 20, rustPatchCount: 1, groupCount: 1, overlayPng: Uint8List(0), rustPixels: 0, leafPixels: 20000);
    expect(none.rustPercentage, 0);
    expect(none.rustFound, isFalse);
  });
}
