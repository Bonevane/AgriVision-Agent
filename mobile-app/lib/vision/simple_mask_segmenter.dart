import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:image/image.dart' as img;

import 'rust_mask_segmenter.dart';

const _mean = [0.485, 0.456, 0.406];
const _std = [0.229, 0.224, 0.225];

/// Wraps the single-image (non-co-saliency) segmentation candidates that
/// all share the same shape: input 'pixel_values' float32
/// [batch,3,224,224], ImageNet-normalized (identical preprocessing to
/// RustClassifier/RustSegmenter — verified against
/// lightweight-models/eval/eval_{pdsnets,pidnet,deeplabv3plus}.py), output
/// 'mask_logits' float32 [batch,1,H,W] raw logits needing sigmoid.
///
/// PIDNet-S's output is 1/8 input resolution (28x28, matching its export's
/// documented raw-output convention) and needs bilinear upsampling back to
/// 224x224 — pass [outputSize] 28 and this class does that upsample the
/// same way (bilinear, align_corners=false) as
/// lightweight-models/eval/eval_pidnet.py's F.interpolate call. PDSNets and
/// DeepLabV3+ already output at full 224x224, so [outputSize] is 224 (no
/// upsampling needed) for those.
class SimpleMaskSegmenter implements RustMaskSegmenter {
  final String assetPath;
  final int outputSize;
  static const inputSize = RustMaskSegmenter.inputSize;

  SimpleMaskSegmenter({required this.assetPath, this.outputSize = inputSize});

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
      throw StateError('SimpleMaskSegmenter.load() must be called first ($assetPath)');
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

    final input = await compute(
      _chwNormalizeBatch,
      _ChwNormalizeBatchRequest(rgbBytesPerPatch, inputSize),
    );

    final batch = patches.length;
    final inputTensor = await OrtValue.fromList(input, [batch, 3, inputSize, inputSize]);

    Map<String, OrtValue>? outputs;
    try {
      outputs = await session.run({'pixel_values': inputTensor});
      final flat = (await outputs['mask_logits']!.asFlattenedList()).cast<num>();

      final smallSize = outputSize * outputSize;
      final masks = <Float32List>[];
      for (var b = 0; b < batch; b++) {
        final base = b * smallSize;
        final small = Float32List(smallSize);
        for (var i = 0; i < smallSize; i++) {
          small[i] = _sigmoid(flat[base + i].toDouble());
        }
        masks.add(outputSize == inputSize ? small : _bilinearUpsample(small, outputSize, outputSize, inputSize, inputSize));
      }
      return masks;
    } finally {
      await inputTensor.dispose();
      if (outputs != null) {
        for (final value in outputs.values) {
          await value.dispose();
        }
      }
    }
  }

  static double _sigmoid(double x) {
    final clipped = x.clamp(-88.0, 88.0);
    return 1.0 / (1.0 + exp(-clipped));
  }
}

/// Bilinear upsample matching PyTorch's F.interpolate(mode='bilinear',
/// align_corners=False) convention: src = (dst + 0.5) * scale - 0.5.
Float32List _bilinearUpsample(Float32List src, int srcW, int srcH, int dstW, int dstH) {
  final dst = Float32List(dstW * dstH);
  final scaleX = srcW / dstW;
  final scaleY = srcH / dstH;
  for (var y = 0; y < dstH; y++) {
    final sy = ((y + 0.5) * scaleY - 0.5).clamp(0.0, srcH - 1.0);
    final y0 = sy.floor();
    final y1 = min(y0 + 1, srcH - 1);
    final fy = sy - y0;
    for (var x = 0; x < dstW; x++) {
      final sx = ((x + 0.5) * scaleX - 0.5).clamp(0.0, srcW - 1.0);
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

class _ChwNormalizeBatchRequest {
  final List<Uint8List> rgbBytesPerPatch;
  final int size;
  const _ChwNormalizeBatchRequest(this.rgbBytesPerPatch, this.size);
}

Float32List _chwNormalizeBatch(_ChwNormalizeBatchRequest request) {
  final size = request.size;
  final patchFloats = 3 * size * size;
  final input = Float32List(request.rgbBytesPerPatch.length * patchFloats);
  var offset = 0;
  for (final bytes in request.rgbBytesPerPatch) {
    for (var c = 0; c < 3; c++) {
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          final pixelByte = bytes[(y * size + x) * 3 + c];
          input[offset++] = (pixelByte / 255.0 - _mean[c]) / _std[c];
        }
      }
    }
  }
  return input;
}
