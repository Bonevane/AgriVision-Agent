import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

import '../services/memory_probe.dart';
import 'patch_grid.dart';
import 'rust_classifier.dart';
import 'rust_mask_segmenter.dart';

class RustPipelineResult {
  final int totalPatches;
  final int rustPatchCount;
  final int groupCount;
  final Uint8List overlayPng;

  RustPipelineResult({
    required this.totalPatches,
    required this.rustPatchCount,
    required this.groupCount,
    required this.overlayPng,
  });

  double get rustPercentage =>
      totalPatches == 0 ? 0 : rustPatchCount / totalPatches * 100;
}

/// Orchestrates the two-stage classify -> segment -> stitch pipeline,
/// mirroring segmentation-baseline/server_onnx.py's inference_image().
/// Reports progress via [onLog] so a UI can show the same stage-by-stage
/// log lines the backend prints.
///
/// [segmenter] can be any of the 5 evaluated candidates (see
/// segmentation_models.dart) behind the shared [RustMaskSegmenter]
/// interface. Patches are still batched in groups of up to [maxGroupSize]
/// -- DCFM needs this (co-saliency cross-patch computation over a group),
/// the other 4 candidates don't need grouping but batching them the same
/// way is harmless and keeps this loop uniform across all 5.
class RustPipeline {
  static const phaseDecode = 'decode';
  static const phasePatch = 'patch';
  static const phaseClassify = 'classify';
  static const phaseSegment = 'segment';
  static const phaseStitch = 'stitch';
  static const phaseOverlay = 'overlay';

  final RustClassifier classifier;
  final RustMaskSegmenter segmenter;

  /// Optional. When set, each stage below tags the native memory sampler
  /// with its phase name, which is what makes per-phase memory (classify
  /// vs segment in particular) separable after the fact. Purely
  /// diagnostic: a null probe changes nothing about the run.
  final MemoryProbe? probe;

  RustPipeline({required this.classifier, required this.segmenter, this.probe});

  Future<RustPipelineResult> run(
    Uint8List imageBytes, {
    void Function(String message)? onLog,
    int patchSize = 224,
    int overlap = 32,
    double confidenceThreshold = 0.5,
    int maxGroupSize = 12,
    int classifyBatchSize = 8,
    int maxDim = 2000,
  }) async {
    void log(String m) => onLog?.call(m);

    await probe?.setPhase(phaseDecode);

    // Decode + downscale run on a background isolate: a cubic resize of a
    // ~16MP photo is a heavy synchronous pure-Dart pixel loop, and doing it
    // on the UI isolate is exactly the lag spike felt the instant "Run" is
    // tapped, before any pipeline stage even starts. Only the raw RGB bytes
    // (TypedData, cheaply transferable) cross the isolate boundary; the
    // img.Image wrapper is reconstructed back on the main isolate, which is
    // a cheap zero-copy-ish wrap, not a recompute.
    final decodeResult = await compute(
      _decodeAndDownscaleIsolate,
      _DecodeDownscaleRequest(imageBytes, maxDim),
    );
    if (decodeResult.width != decodeResult.originalWidth ||
        decodeResult.height != decodeResult.originalHeight) {
      log('Downscaling image from ${decodeResult.originalWidth}x${decodeResult.originalHeight} '
          'to ${decodeResult.width}x${decodeResult.height} (max dimension: $maxDim)');
    }
    final decoded = img.Image.fromBytes(
      width: decodeResult.width,
      height: decodeResult.height,
      bytes: decodeResult.rgbBytes.buffer,
      numChannels: 3,
      order: img.ChannelOrder.rgb,
    );

    await probe?.setPhase(phasePatch);
    log('Stage 1: creating patches (${decoded.width}x${decoded.height})...');
    final grid = createPatches(decoded, patchSize: patchSize, overlap: overlap);
    log('Created ${grid.patches.length} patches (${grid.rows}x${grid.cols} grid, step ${grid.stepSize})');

    // Batched (matching the backend's classify_patches_with_vit's
    // batch_size=8), not one native call per patch: each call crosses into
    // a background isolate (see RustClassifier.classifyBatch) and a
    // MethodChannel round-trip, both of which have real per-call overhead
    // that dominates for something as small as a single 224x224 patch.
    await probe?.setPhase(phaseClassify);
    log('Stage 1: classifying patches with ViT...');
    final rustIndices = <int>[];
    for (var i = 0; i < grid.patches.length; i += classifyBatchSize) {
      final end = min(i + classifyBatchSize, grid.patches.length);
      final batchPatches = grid.patches.sublist(i, end);
      final results = await classifier.classifyBatch(batchPatches);
      for (var j = 0; j < results.length; j++) {
        if (results[j].rustConfidence >= confidenceThreshold) {
          rustIndices.add(i + j);
        }
      }
    }
    log('Found ${rustIndices.length} rust patches out of ${grid.patches.length} total patches');

    // Fixed-size accumulator canvas (one width*height buffer regardless of
    // patch count). Each batch's masks are stitched in immediately after
    // that batch completes and then go out of scope, instead of collecting
    // every batch's masks in a list until the end — peak memory is "one
    // batch's worth of masks" (12 x 224x224 floats) rather than "every rust
    // patch's mask" (which scales with image size).
    final canvasWidth = decoded.width;
    final canvasHeight = decoded.height;
    final canvasResult = Float32List(canvasWidth * canvasHeight);
    final canvasWeight = Float32List(canvasWidth * canvasHeight);
    var groupCount = 0;

    if (rustIndices.isNotEmpty) {
      await probe?.setPhase(phaseSegment);
      log('Stage 2: running segmentation on rust patches...');
      for (var g = 0; g < rustIndices.length; g += maxGroupSize) {
        final end = min(g + maxGroupSize, rustIndices.length);
        final groupIndices = rustIndices.sublist(g, end);
        final groupPatches = groupIndices.map((i) => grid.patches[i]).toList();
        groupCount++;
        log('  Segmentation batch $groupCount: ${groupPatches.length} patch(es)');

        final masks = await segmenter.segmentGroup(groupPatches);
        _stitchGroupIntoCanvas(
          masks,
          groupIndices,
          grid,
          canvasResult,
          canvasWeight,
          canvasWidth,
          canvasHeight,
        );
        // masks/groupPatches fall out of scope here and are eligible for
        // GC before the next group's patches are even decoded.
      }
      await probe?.setPhase(phaseStitch);
      log('Stage 3: normalizing stitched mask...');
      _normalizeCanvas(canvasResult, canvasWeight);
    } else {
      log('No rust patches found, skipping segmentation');
    }

    await probe?.setPhase(phaseOverlay);
    log('Stage 4: building overlay image...');
    final overlay = _buildOverlay(decoded, canvasResult);

    return RustPipelineResult(
      totalPatches: grid.patches.length,
      rustPatchCount: rustIndices.length,
      groupCount: groupCount,
      overlayPng: Uint8List.fromList(img.encodePng(overlay)),
    );
  }

  /// Accumulates one batch's masks into the shared canvas. Overlapping
  /// regions are summed here and divided by [_normalizeCanvas] once all
  /// batches are in — this is a simplified version of the backend's
  /// stitch_patches(), which additionally feathers patch edges with a
  /// fade-weighted blend to hide seams.
  void _stitchGroupIntoCanvas(
    List<Float32List> masks,
    List<int> patchIndices,
    PatchGrid grid,
    Float32List canvasResult,
    Float32List canvasWeight,
    int width,
    int height,
  ) {
    for (var i = 0; i < patchIndices.length && i < masks.length; i++) {
      final mask = masks[i];
      final info = grid.patchInfo[patchIndices[i]];
      final endX = min(info.x + info.w, width);
      final endY = min(info.y + info.h, height);

      for (var y = info.y; y < endY; y++) {
        final maskRow = (y - info.y) * info.w;
        final canvasRow = y * width;
        for (var x = info.x; x < endX; x++) {
          final v = mask[maskRow + (x - info.x)];
          canvasResult[canvasRow + x] += v;
          canvasWeight[canvasRow + x] += 1;
        }
      }
    }
  }

  void _normalizeCanvas(Float32List canvasResult, Float32List canvasWeight) {
    for (var i = 0; i < canvasResult.length; i++) {
      if (canvasWeight[i] > 0) canvasResult[i] /= canvasWeight[i];
    }
  }

  /// Renders the original image with a red tint over rust-mask regions.
  img.Image _buildOverlay(img.Image original, Float32List mask) {
    final overlay = img.Image.from(original);
    for (var y = 0; y < overlay.height; y++) {
      for (var x = 0; x < overlay.width; x++) {
        final m = mask[y * overlay.width + x];
        if (m <= 0.05) continue;
        final pixel = overlay.getPixel(x, y);
        final alpha = min(m, 1.0);
        final r = pixel.r + (255 - pixel.r) * alpha;
        final g = pixel.g * (1 - alpha * 0.6);
        final b = pixel.b * (1 - alpha * 0.6);
        overlay.setPixelRgb(x, y, r, g, b);
      }
    }
    return overlay;
  }
}

/// Request payload for [_decodeAndDownscaleIsolate]. Only the encoded
/// image bytes (TypedData) cross into the background isolate.
class _DecodeDownscaleRequest {
  final Uint8List imageBytes;
  final int maxDim;
  const _DecodeDownscaleRequest(this.imageBytes, this.maxDim);
}

class _DecodeDownscaleResult {
  final Uint8List rgbBytes;
  final int width;
  final int height;
  final int originalWidth;
  final int originalHeight;
  const _DecodeDownscaleResult({
    required this.rgbBytes,
    required this.width,
    required this.height,
    required this.originalWidth,
    required this.originalHeight,
  });
}

/// Top-level (not a class method) so compute() can run it in a spawned
/// isolate. Decodes [request.imageBytes] and downscales to
/// [request.maxDim] (matching server_onnx.py's resize_image_max_dim(),
/// called before patching on the backend to keep patch count manageable on
/// ultra-high-res photos — the single biggest speed lever in the backend's
/// benchmarks, 432 patches -> 88 patches). The backend uses PIL's Lanczos
/// filter; the Dart `image` package has no Lanczos option, so `cubic` (its
/// highest-quality filter) is used instead.
///
/// Running this in its own isolate does double duty: it moves a heavy
/// synchronous pixel loop off the UI isolate (the lag felt right when
/// "Run" is tapped, before any pipeline stage even starts), and the
/// full-resolution decoded buffer (~60MB for a 3456x4608 photo) never
/// exists anywhere but this isolate's own heap — it's gone the moment the
/// isolate exits, rather than merely "eligible for GC" on the main isolate.
_DecodeDownscaleResult _decodeAndDownscaleIsolate(
  _DecodeDownscaleRequest request,
) {
  final fullRes = img.decodeImage(request.imageBytes);
  if (fullRes == null) throw ArgumentError('Could not decode image bytes');

  final originalWidth = fullRes.width;
  final originalHeight = fullRes.height;

  var result = fullRes;
  final currentMax = max(fullRes.width, fullRes.height);
  if (request.maxDim > 0 && currentMax > request.maxDim) {
    final scale = request.maxDim / currentMax;
    final newWidth = (fullRes.width * scale).round();
    final newHeight = (fullRes.height * scale).round();
    result = img.copyResize(
      fullRes,
      width: newWidth,
      height: newHeight,
      interpolation: img.Interpolation.cubic,
    );
  }

  return _DecodeDownscaleResult(
    rgbBytes: result.getBytes(order: img.ChannelOrder.rgb),
    width: result.width,
    height: result.height,
    originalWidth: originalWidth,
    originalHeight: originalHeight,
  );
}
