import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:image/image.dart' as img;

import 'rust_mask_segmenter.dart';

/// Wraps the YOLO26-seg ONNX export (Ultralytics `nms=True` export: NMS is
/// already baked into the graph). Fixed batch size 1 (Ultralytics' NMS
/// export is not batch-dynamic), so patches are run one at a time.
///
/// Preprocessing is plain 0-1 scaling with NO ImageNet mean/std subtraction
/// (Ultralytics' own convention — different from the other 4 candidates,
/// which were all trained/evaluated with ImageNet normalization).
///
/// Outputs:
///   output0: [1, 300, 38] -- up to 300 post-NMS detections, each row
///     [x1, y1, x2, y2, conf, cls, mask_coef(32)] in absolute 224-space
///     pixel coordinates (cls is always 0 here, single "rust" class).
///   output1: [1, 32, 56, 56] -- mask prototypes.
///
/// A 0.25 confidence cutoff is applied here to match
/// lightweight-models/eval/eval_yolo26seg.py's run_yolo_on_patch(), which
/// calls Ultralytics' model.predict() with its default conf=0.25 --
/// verified directly (a real NWRD test patch that scored 0 boxes through
/// predict() had its highest raw ONNX-graph detection at conf=0.19, i.e.
/// the graph's own baked-in NMS threshold is looser than 0.25, so the cutoff
/// must be re-applied here to reproduce the same evaluated F1/IoU numbers).
///
/// Returns the UNION of all above-threshold instance masks per patch
/// (matching run_yolo_on_patch(), since NWRD's ground truth is a single
/// rust/no-rust mask, not per-instance) as a binary (0.0/1.0) 224x224 mask.
class YoloSegmenter implements RustMaskSegmenter {
  final String assetPath;
  static const inputSize = RustMaskSegmenter.inputSize;
  static const protoSize = 56;
  static const numProtos = 32;
  static const maxDetections = 300;
  static const confThreshold = 0.25;
  static const maskThreshold = 0.5;

  YoloSegmenter({required this.assetPath});

  OrtSession? _session;

  @override
  bool get isLoaded => _session != null;

  @override
  Future<void> load() async {
    final ort = OnnxRuntime();
    _session = await ort.createSessionFromAsset(
      assetPath,
      options: OrtSessionOptions(useArena: false),
    );
  }

  @override
  Future<void> dispose() async {
    await _session?.close();
    _session = null;
  }

  @override
  Future<List<Float32List>> segmentGroup(List<img.Image> patches) async {
    final session = _session;
    if (session == null) {
      throw StateError('YoloSegmenter.load() must be called first ($assetPath)');
    }
    if (patches.isEmpty) return [];

    final rgbBytesPerPatch = patches
        .map((patch) {
          final resized = (patch.width == inputSize && patch.height == inputSize)
              ? patch
              : img.copyResize(patch, width: inputSize, height: inputSize);
          return resized.getBytes(order: img.ChannelOrder.rgb);
        })
        .toList(growable: false);

    final normalized = await compute(_chwScaleBatch, _ChwScaleBatchRequest(rgbBytesPerPatch, inputSize));

    final masks = <Float32List>[];
    final patchFloats = 3 * inputSize * inputSize;
    for (var p = 0; p < patches.length; p++) {
      final patchInput = Float32List.sublistView(normalized, p * patchFloats, (p + 1) * patchFloats);
      final inputTensor = await OrtValue.fromList(patchInput, [1, 3, inputSize, inputSize]);

      Map<String, OrtValue>? outputs;
      try {
        outputs = await session.run({'images': inputTensor});
        final detections = (await outputs['output0']!.asFlattenedList()).cast<num>();
        final protos = (await outputs['output1']!.asFlattenedList()).cast<num>();
        masks.add(_decodePatch(detections, protos));
      } finally {
        await inputTensor.dispose();
        if (outputs != null) {
          for (final value in outputs.values) {
            await value.dispose();
          }
        }
      }
    }
    return masks;
  }

  /// Decodes one patch's [300,38] detections + [32,56,56] protos into a
  /// binary union mask, matching Ultralytics' process_mask(): mask
  /// coefficients are matmul'd against the prototypes at proto resolution,
  /// sigmoided, cropped to the (proto-scaled) detection box, THEN upsampled
  /// to full input resolution and thresholded -- in that order.
  Float32List _decodePatch(List<num> detections, List<num> protos) {
    final canvas = Float32List(inputSize * inputSize);
    const rowLen = 6 + numProtos;
    final protoHW = protoSize * protoSize;
    final scale = protoSize / inputSize; // 56/224

    for (var d = 0; d < maxDetections; d++) {
      final base = d * rowLen;
      final conf = detections[base + 4].toDouble();
      if (conf < confThreshold) continue;

      final x1 = detections[base + 0].toDouble();
      final y1 = detections[base + 1].toDouble();
      final x2 = detections[base + 2].toDouble();
      final y2 = detections[base + 3].toDouble();

      // Box scaled into 56x56 proto-space, clamped, half-open pixel-index
      // range -- a disclosed simplification of Ultralytics' continuous
      // crop_mask (fine here since the final result is a thresholded union
      // across instances, not per-instance geometry).
      final bx0 = (x1 * scale).floor().clamp(0, protoSize);
      final by0 = (y1 * scale).floor().clamp(0, protoSize);
      final bx1 = (x2 * scale).ceil().clamp(0, protoSize);
      final by1 = (y2 * scale).ceil().clamp(0, protoSize);
      if (bx1 <= bx0 || by1 <= by0) continue;

      // logits56[y,x] = sum_c coef[c] * protos[c,y,x]
      final small = Float32List(protoHW);
      for (var y = by0; y < by1; y++) {
        for (var x = bx0; x < bx1; x++) {
          final idx = y * protoSize + x;
          var sum = 0.0;
          for (var c = 0; c < numProtos; c++) {
            sum += detections[base + 6 + c].toDouble() * protos[c * protoHW + idx].toDouble();
          }
          small[idx] = _sigmoid(sum);
        }
      }

      final upsampled = _bilinearUpsampleRegion(small, protoSize, protoSize, inputSize, inputSize, bx0, by0, bx1, by1, scale);
      for (var i = 0; i < canvas.length; i++) {
        if (upsampled[i] > maskThreshold) canvas[i] = 1.0;
      }
    }
    return canvas;
  }

  static double _sigmoid(double x) {
    final clipped = x.clamp(-88.0, 88.0);
    return 1.0 / (1.0 + exp(-clipped));
  }
}

/// Bilinear-upsamples [src] (56x56, only [bx0,bx1)x[by0,by1) populated —
/// the rest is implicitly 0 from crop_mask) to [dstW]x[dstH], matching
/// PyTorch's F.interpolate(mode='bilinear', align_corners=False). Only
/// destination pixels whose source footprint overlaps the cropped region
/// are computed; everything else is left at 0.
Float32List _bilinearUpsampleRegion(
  Float32List src,
  int srcW,
  int srcH,
  int dstW,
  int dstH,
  int bx0,
  int by0,
  int bx1,
  int by1,
  double scale,
) {
  final dst = Float32List(dstW * dstH);
  final srcScale = srcW / dstW; // == scale (56/224), same both axes here
  // Destination pixel range whose bilinear footprint can touch the cropped
  // source box (with 1px margin for the interpolation neighborhood).
  final dx0 = ((bx0 - 1) / scale).floor().clamp(0, dstW);
  final dy0 = ((by0 - 1) / scale).floor().clamp(0, dstH);
  final dx1 = ((bx1 + 1) / scale).ceil().clamp(0, dstW);
  final dy1 = ((by1 + 1) / scale).ceil().clamp(0, dstH);

  for (var y = dy0; y < dy1; y++) {
    final sy = ((y + 0.5) * srcScale - 0.5).clamp(0.0, srcH - 1.0);
    final y0 = sy.floor();
    final y1 = min(y0 + 1, srcH - 1);
    final fy = sy - y0;
    for (var x = dx0; x < dx1; x++) {
      final sx = ((x + 0.5) * srcScale - 0.5).clamp(0.0, srcW - 1.0);
      final x0 = sx.floor();
      final x1 = min(x0 + 1, srcW - 1);
      final fx = sx - x0;

      final v00 = src[y0 * srcW + x0];
      final v01 = src[y0 * srcW + x1];
      final v10 = src[y1 * srcW + x0];
      final v11 = src[y1 * srcW + x1];

      final top = v00 + (v01 - v00) * fx;
      final bottom = v10 + (v11 - v10) * fx;
      dst[y * dstW + x] = top + (bottom - top) * fy;
    }
  }
  return dst;
}

class _ChwScaleBatchRequest {
  final List<Uint8List> rgbBytesPerPatch;
  final int size;
  const _ChwScaleBatchRequest(this.rgbBytesPerPatch, this.size);
}

/// Plain /255.0 CHW scaling (no ImageNet normalization) -- Ultralytics'
/// own preprocessing convention.
Float32List _chwScaleBatch(_ChwScaleBatchRequest request) {
  final size = request.size;
  final patchFloats = 3 * size * size;
  final input = Float32List(request.rgbBytesPerPatch.length * patchFloats);
  var offset = 0;
  for (final bytes in request.rgbBytesPerPatch) {
    for (var c = 0; c < 3; c++) {
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          input[offset++] = bytes[(y * size + x) * 3 + c] / 255.0;
        }
      }
    }
  }
  return input;
}
