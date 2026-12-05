import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../services/memory_probe.dart';
import 'patch_grid.dart';
import 'rust_classifier.dart';
import 'rust_mask_segmenter.dart';
import 'scan_photo.dart';

class RustPipelineResult {
  final int totalPatches;
  final int rustPatchCount;
  final int groupCount;
  final Uint8List overlayPng;

  /// Pixels the stitched rust mask marks (> [RustPipeline.maskThreshold]).
  final int rustPixels;

  /// Plant-tissue pixels ([isLeafPixel]) plus rust pixels.
  final int leafPixels;

  RustPipelineResult({
    required this.totalPatches,
    required this.rustPatchCount,
    required this.groupCount,
    required this.overlayPng,
    required this.rustPixels,
    required this.leafPixels,
  });

  /// Severity as the spray rules and the Cobb scale define it: % of the leaf
  /// area with rust. On the paper's 90 case photos this is within 0.45 points
  /// of the hand-drawn masks on average and in the same Cobb band 88% of the
  /// time (paper/cases/severity_def.py).
  double get rustPercentage => leafPixels == 0 ? 0 : rustPixels / leafPixels * 100;

  /// The share of 224 px patches the classifier called rust. Not a severity:
  /// one rust stripe makes a whole patch count (mean 19% on the case photos,
  /// against 1.4% of the leaf). Kept for the benchmark and logs.
  double get patchSharePercent => totalPatches == 0 ? 0 : rustPatchCount / totalPatches * 100;

  bool get rustFound => rustPixels > 0;
}

/// Plant tissue by colour, as eval_leaf_skip.py and the paper's oracle: HSV on
/// PIL's 0-255 scale, hue 10..75 (orange to green), saturation >= 46 (drops
/// sky, white, shadow), value >= 31 (drops near-black).
bool isLeafPixel(int r, int g, int b) {
  final maxc = max(r, max(g, b));
  final minc = min(r, min(g, b));
  if (maxc < 31 || maxc == minc) return false;
  final delta = (maxc - minc).toDouble();
  if ((delta / maxc * 255).floor() < 46) return false;
  double h;
  if (maxc == r) {
    h = (g - b) / delta;
  } else if (maxc == g) {
    h = 2 + (b - r) / delta;
  } else {
    h = 4 + (r - g) / delta;
  }
  h = (h / 6) % 1.0;
  final h255 = (h * 255).floor();
  return h255 >= 10 && h255 <= 75;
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

  /// For one-off photos. A scan uses [runPhoto] with the [ScanPhoto] triage
  /// already decoded.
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
    final photo = ScanPhoto(imageBytes);
    try {
      return await runPhoto(
        photo,
        onLog: onLog,
        patchSize: patchSize,
        overlap: overlap,
        confidenceThreshold: confidenceThreshold,
        maxGroupSize: maxGroupSize,
        classifyBatchSize: classifyBatchSize,
        maxDim: maxDim,
      );
    } finally {
      await photo.release();
    }
  }

  Future<RustPipelineResult> runPhoto(
    ScanPhoto photo, {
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

    // Decode (once per scan, shared with triage) and shrink happen on the
    // vision worker, so neither the heavy pixel loops nor the full-size
    // buffer touch the UI isolate. Only the shrunk RGB bytes come back.
    final shrunk = await photo.downscaled(maxDim);
    if (shrunk.width != shrunk.originalWidth || shrunk.height != shrunk.originalHeight) {
      log('Downscaling image from ${shrunk.originalWidth}x${shrunk.originalHeight} '
          'to ${shrunk.width}x${shrunk.height} (max dimension: $maxDim)');
    }
    final decoded = shrunk.toImage();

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
    final (rustPx, leafPx) = _leafArea(decoded, canvasResult);
    log('Rust on ${leafPx == 0 ? 0 : (rustPx / leafPx * 100).toStringAsFixed(2)}% of the leaf '
        '($rustPx of $leafPx leaf pixels)');

    return RustPipelineResult(
      totalPatches: grid.patches.length,
      rustPatchCount: rustIndices.length,
      groupCount: groupCount,
      overlayPng: Uint8List.fromList(img.encodePng(overlay)),
      rustPixels: rustPx,
      leafPixels: leafPx,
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

  /// Mask above this counts as rust (eval_leaf_skip.py MASK_THRESHOLD).
  static const maskThreshold = 0.5;

  /// (rust pixels, leaf pixels): leaf = plant-coloured or rust.
  (int, int) _leafArea(img.Image image, Float32List mask) {
    var rust = 0, leaf = 0;
    for (var y = 0; y < image.height; y++) {
      final row = y * image.width;
      for (var x = 0; x < image.width; x++) {
        if (mask[row + x] > maskThreshold) {
          rust++;
          leaf++;
        } else {
          final p = image.getPixel(x, y);
          if (isLeafPixel(p.r.toInt(), p.g.toInt(), p.b.toInt())) leaf++;
        }
      }
    }
    return (rust, leaf);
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
