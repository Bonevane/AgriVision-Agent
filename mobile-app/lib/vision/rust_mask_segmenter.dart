import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Common interface every segmentation-model candidate implements, so
/// [RustPipeline]/[WheatAgentService] can call whichever one the user has
/// selected without knowing its internals (co-saliency grouping, plain
/// single-patch inference, or YOLO's detection+mask-prototype decode).
///
/// All patches passed to [segmentGroup] are already exactly
/// [RustMaskSegmenter.inputSize] x [RustMaskSegmenter.inputSize] (see
/// patch_grid.dart), and the returned list is one 224x224 mask (row-major
/// Float32List, values in [0,1], one value per pixel) per input patch, in
/// the same order.
abstract class RustMaskSegmenter {
  static const inputSize = 224;

  bool get isLoaded;
  Future<void> load();
  Future<void> dispose();
  Future<List<Float32List>> segmentGroup(List<img.Image> patches);
}
