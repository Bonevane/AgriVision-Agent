import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:image/image.dart' as img;

import 'rust_mask_segmenter.dart';

const _mean = [0.485, 0.456, 0.406];
const _std = [0.229, 0.224, 0.225];

/// Wraps the quantized DCFM co-saliency segmentation model
/// (dcfm_model_dynamic_quantized.onnx).
///
/// DCFM is a *co-saliency* model: its 'x' input takes a batch of related
/// patches (a "group" of rust-classified patches from the same image) and
/// produces one mask per patch, matching
/// segmentation-baseline/server_onnx.py's run_dcfm_on_groups(), which takes
/// the last of the model's 4 output heads and applies sigmoid.
class RustSegmenter implements RustMaskSegmenter {
  // Dynamically quantized with QUInt8 weights — see the note in
  // rust_classifier.dart for why (ConvInteger's uint8xuint8-only CPU
  // kernel vs. the original QInt8-weight quantization that crashed).
  static const _assetPath = 'assets/models/dcfm_model_dynamic_quantized_mobile.onnx';
  static const inputSize = 224;

  OrtSession? _session;

  @override
  bool get isLoaded => _session != null;

  @override
  Future<void> load() async {
    final ort = OnnxRuntime();
    // useArena: false matches the backend's enable_cpu_mem_arena = False
    // (server_onnx.py) — see the note in rust_classifier.dart. This
    // matters most here: DCFM's VGG-16-style backbone plus its co-saliency
    // cross-patch computation over a batch of up to 12 images has a much
    // larger transient activation working set per call than the
    // classifier, so an unbounded, never-shrinking arena has a lot more
    // room to inflate here than elsewhere in the app.
    _session = await ort.createSessionFromAsset(
      _assetPath,
      options: OrtSessionOptions(useArena: false),
    );
  }

  @override
  Future<void> dispose() async {
    await _session?.close();
    _session = null;
  }

  /// Runs co-saliency segmentation on a group of patches (max ~12, matching
  /// the backend's group_rust_patches). Returns one 224x224 sigmoid mask
  /// (row-major Float32List, values in [0,1]) per input patch.
  @override
  Future<List<Float32List>> segmentGroup(List<img.Image> patches) async {
    final session = _session;
    if (session == null) {
      throw StateError('RustSegmenter.load() must be called first');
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

    // Same isolate-offload rationale as RustClassifier: this batched CHW
    // normalize loop runs on a background isolate via compute() so it
    // doesn't jank the UI thread, and its scratch memory is reclaimed when
    // the isolate exits instead of piling up on the main isolate's heap.
    final input = await compute(
      _chwNormalizeBatch,
      _ChwNormalizeBatchRequest(rgbBytesPerPatch, inputSize),
    );

    final batch = patches.length;
    final inputTensor = await OrtValue.fromList(input, [batch, 3, inputSize, inputSize]);

    Map<String, OrtValue>? outputs;
    try {
      outputs = await session.run({'x': inputTensor});

      // Backend takes outputs[-1] (last head) as the final prediction; the
      // other 3 heads are unused but still need disposing (see finally
      // below) since ORT allocates native memory for all 4 regardless.
      final finalOutput = outputs['pred4'] ?? outputs.values.last;
      final flat = (await finalOutput.asFlattenedList()).cast<num>();

      final maskSize = inputSize * inputSize;
      final masks = <Float32List>[];
      for (var b = 0; b < batch; b++) {
        final mask = Float32List(maskSize);
        final base = b * maskSize;
        for (var i = 0; i < maskSize; i++) {
          mask[i] = _sigmoid(flat[base + i].toDouble());
        }
        masks.add(mask);
      }
      return masks;
    } finally {
      // OrtValue wraps a native direct ByteBuffer, invisible to Dart's GC
      // pressure signals — undisposed tensors from every group (this model
      // returns 4 output heads per call) were piling up across a run
      // instead of being freed as we go.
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
