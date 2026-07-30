import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:image/image.dart' as img;

const _mean = [0.485, 0.456, 0.406];
const _std = [0.229, 0.224, 0.225];

/// Wraps the quantized ViT rust classifier (vit_model_quantized.onnx).
///
/// Input: 'pixel_values' float32 [batch, 3, 224, 224], ImageNet-normalized.
/// Output: 'logits' float32 [batch, 2] -> softmax gives [non_rust, rust].
/// Matches the preprocessing in Wheat-Agent-Backend/server_onnx.py.
class RustClassifier {
  // Dynamically quantized with QUInt8 (not QInt8) weights, via
  // Wheat-Agent-Backend/quantize_onnx_mobile.py. ConvInteger's CPU kernel
  // historically only implements uint8(activation) x uint8(weight); the
  // original vit_model_quantized.onnx used QInt8 weights, producing an
  // unsupported uint8xint8 ConvInteger node that crashed on Android with
  // ORT_NOT_IMPLEMENTED. QUInt8 weights keep it in the always-supported
  // uint8xuint8 combination, at the same INT8 size/speed benefit.
  static const _assetPath = 'assets/models/vit_model_quantized_mobile.onnx';
  static const inputSize = 224;

  OrtSession? _session;

  bool get isLoaded => _session != null;

  Future<void> load() async {
    final ort = OnnxRuntime();
    // useArena: false matches the backend's enable_cpu_mem_arena = False
    // (server_onnx.py). ORT's memory arena pre-allocates and caches memory
    // blocks per session, growing to fit the largest transient working set
    // it's seen and never shrinking back — a documented case
    // (microsoft/onnxruntime#11627) showed this inflate a 2MB model's
    // memory use ~27x (200MB -> 6GB). Disabling it trades a little
    // allocation overhead per call for memory that's actually released.
    _session = await ort.createSessionFromAsset(
      _assetPath,
      options: OrtSessionOptions(useArena: false),
    );
  }

  Future<void> dispose() async {
    await _session?.close();
    _session = null;
  }

  /// Classifies a single 224x224 patch. For full-image inference, use
  /// RustPipeline, which tiles the image into patches (matching
  /// server_onnx.py's create_patches) and aggregates results across them
  /// via [classifyBatch].
  Future<RustClassification> classify(Uint8List imageBytes) async {
    final decoded = img.decodeImage(imageBytes);
    if (decoded == null) {
      throw ArgumentError('Could not decode image bytes');
    }
    final resized = img.copyResize(
      decoded,
      width: inputSize,
      height: inputSize,
      interpolation: img.Interpolation.linear,
    );
    return (await classifyBatch([resized])).single;
  }

  /// Classifies a batch of patches (already sized to [inputSize] x
  /// [inputSize]) in one native inference call, matching the backend's
  /// classify_patches_with_vit(batch_size=8).
  ///
  /// Batching matters here for more than throughput: compute() spawns a
  /// fresh isolate per call, and isolate-spawn overhead is real (new heap,
  /// VM setup, message serialization). Calling it once per patch in an
  /// 88-patch loop means ~88 isolate spawns per run — for work this small
  /// per item, that overhead can exceed the work itself, making things both
  /// slower AND transiently heavier than doing the preprocessing inline
  /// ever was. Batching drops that to ~11 calls for 88 patches (8 per
  /// batch), matching how DCFM's group-of-12 batching already behaves.
  Future<List<RustClassification>> classifyBatch(
    List<img.Image> patches,
  ) async {
    final session = _session;
    if (session == null) {
      throw StateError('RustClassifier.load() must be called first');
    }
    if (patches.isEmpty) return [];

    final rgbBytesPerPatch = patches
        .map((patch) {
          final resized = (patch.width == inputSize && patch.height == inputSize)
              ? patch
              : img.copyResize(
                  patch,
                  width: inputSize,
                  height: inputSize,
                  interpolation: img.Interpolation.linear,
                );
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
      final flat = (await outputs['logits']!.asFlattenedList()).cast<num>();

      final results = <RustClassification>[];
      for (var b = 0; b < batch; b++) {
        final base = b * 2;
        final probs = _softmax([flat[base].toDouble(), flat[base + 1].toDouble()]);
        results.add(RustClassification(
          nonRustConfidence: probs[0],
          rustConfidence: probs[1],
        ));
      }
      return results;
    } finally {
      // OrtValue wraps a native direct ByteBuffer, not a Dart heap object —
      // Dart's GC has no visibility into that native memory pressure, so
      // relying on eventual finalization let undisposed tensors from every
      // batch pile up across a run instead of being freed as we go.
      await inputTensor.dispose();
      if (outputs != null) {
        for (final value in outputs.values) {
          await value.dispose();
        }
      }
    }
  }

  static List<double> _softmax(List<double> logits) {
    final maxLogit = logits.reduce(max);
    final exps = logits.map((l) => exp(l - maxLogit)).toList();
    final sum = exps.reduce((a, b) => a + b);
    return exps.map((e) => e / sum).toList();
  }
}

/// Request payload for [_chwNormalizeBatch]. Only TypedData/primitive
/// fields, so it crosses cleanly into the background isolate spawned by
/// compute().
class _ChwNormalizeBatchRequest {
  final List<Uint8List> rgbBytesPerPatch;
  final int size;
  const _ChwNormalizeBatchRequest(this.rgbBytesPerPatch, this.size);
}

/// Top-level (not a class method) so compute() can run it in a spawned
/// isolate. Converts a batch of HWC-RGB uint8 patches into one
/// ImageNet-normalized, batch-major CHW float32 tensor.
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

class RustClassification {
  final double nonRustConfidence;
  final double rustConfidence;

  RustClassification({
    required this.nonRustConfidence,
    required this.rustConfidence,
  });

  bool get isRust => rustConfidence > nonRustConfidence;
}
