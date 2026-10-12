import 'dart:math';

import 'package:image/image.dart' as img;

/// Position of a patch within the original image.
class PatchInfo {
  final int x, y, w, h;
  const PatchInfo(this.x, this.y, this.w, this.h);
}

class PatchGrid {
  final List<img.Image> patches;
  final List<PatchInfo> patchInfo;
  final int rows, cols, stepSize;

  const PatchGrid({
    required this.patches,
    required this.patchInfo,
    required this.rows,
    required this.cols,
    required this.stepSize,
  });
}

/// Tiles [image] into overlapping patchSize x patchSize crops, matching
/// segmentation-baseline/server_onnx.py's create_patches().
PatchGrid createPatches(
  img.Image image, {
  int patchSize = 224,
  int overlap = 32,
}) {
  final width = image.width;
  final height = image.height;
  final stepSize = patchSize - overlap;

  final cols = ((width - overlap) / stepSize).ceil();
  final rows = ((height - overlap) / stepSize).ceil();

  final patches = <img.Image>[];
  final patchInfo = <PatchInfo>[];

  for (var row = 0; row < rows; row++) {
    for (var col = 0; col < cols; col++) {
      var x = col * stepSize;
      var y = row * stepSize;
      x = min(x, width - patchSize);
      y = min(y, height - patchSize);
      x = max(x, 0);
      y = max(y, 0);

      final patch = img.copyCrop(image, x: x, y: y, width: patchSize, height: patchSize);
      patches.add(patch);
      patchInfo.add(PatchInfo(x, y, patchSize, patchSize));
    }
  }

  return PatchGrid(
    patches: patches,
    patchInfo: patchInfo,
    rows: rows,
    cols: cols,
    stepSize: stepSize,
  );
}
