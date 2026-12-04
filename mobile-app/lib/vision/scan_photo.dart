import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'vision_worker.dart';

/// A photo being scanned, decoded once and shared by the triage model and the
/// rust pipeline.
///
/// Decoding a 12-16 MP JPEG is the heaviest single step before any model runs,
/// and the scan used to do it twice: once for triage, once more for the rust
/// pipeline. Now the full-size image is decoded once, with its EXIF rotation
/// applied, and stays inside the [VisionWorker] (so the ~50 MB buffer never
/// crosses to the UI isolate). Triage gets its 224 px input from it; the rust
/// pipeline gets the shrunk copy, after which the full-size one is dropped.
///
/// Call [release] when the scan is over (ScanService does).
class ScanPhoto {
  ScanPhoto(this.bytes, {VisionWorker? worker}) : _worker = worker ?? VisionWorker.shared;

  final Uint8List bytes;
  final VisionWorker _worker;
  Future<int>? _id;

  Future<int> _held() => _id ??= _hold(_worker, bytes);

  /// Model input for the triage classifier: the whole photo resized to
  /// [width] x [height] (aspect not kept), then (x/255 - mean) / std, CHW.
  Future<Float32List> triageInput(int width, int height, List<double> mean, List<double> std) async {
    final id = await _held();
    return onVisionWorker(_triageInputOf, (id, width, height, mean, std), worker: _worker);
  }

  /// The photo shrunk so its longer side is at most [maxDim] (cubic), as RGB
  /// bytes. Drops the full-size copy: everything that needs it runs first.
  Future<DownscaledPhoto> downscaled(int maxDim) async {
    final pending = _held();
    _id = null;
    try {
      return await onVisionWorker(_downscaleAndDrop, (await pending, maxDim), worker: _worker);
    } finally {
      _worker.unhold();
    }
  }

  /// Frees the full-size copy if it is still held.
  Future<void> release() async {
    final pending = _id;
    if (pending == null) return;
    _id = null;
    try {
      await onVisionWorker(_drop, await pending, worker: _worker);
    } catch (_) {
      // The decode failed or the worker stopped; nothing is held either way.
    } finally {
      _worker.unhold();
    }
  }
}

class DownscaledPhoto {
  final Uint8List rgb;
  final int width, height, originalWidth, originalHeight;
  const DownscaledPhoto(this.rgb, this.width, this.height, this.originalWidth, this.originalHeight);

  img.Image toImage() => img.Image.fromBytes(
        width: width,
        height: height,
        bytes: rgb.buffer,
        numChannels: 3,
        order: img.ChannelOrder.rgb,
      );
}

/// Whoever clears ScanPhoto._id (downscaled or release) unholds, once.
Future<int> _hold(VisionWorker worker, Uint8List bytes) {
  worker.hold();
  return onVisionWorker(_decodeAndKeep, bytes, worker: worker);
}

// Everything below runs inside the worker isolate; these statics are the
// worker's own copies.
final _photos = <int, img.Image>{};
var _nextPhoto = 0;

int _decodeAndKeep(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw ArgumentError('Could not decode image bytes');
  final id = _nextPhoto++;
  _photos[id] = img.bakeOrientation(decoded);
  return id;
}

img.Image _photo(int id) => _photos[id] ?? (throw StateError('Photo $id is no longer held'));

Float32List _triageInputOf((int, int, int, List<double>, List<double>) r) {
  final (id, width, height, mean, std) = r;
  return triageInputFrom(_photo(id), width, height, mean, std);
}

/// Matches triage-model/triage/data.py eval_transform on an already
/// EXIF-rotated image. Resize uses `average` (box filter), not `linear`:
/// PIL's bilinear antialiases when shrinking, Dart's linear doesn't. On a
/// 3456x4608 phone photo shrunk to 224x224, linear was 7.5/255 off PIL on
/// average (p99 66), average 1.6 (p99 10).
Float32List triageInputFrom(img.Image oriented, int width, int height, List<double> mean, List<double> std) {
  final resized = img.copyResize(oriented, width: width, height: height, interpolation: img.Interpolation.average);
  final rgb = resized.getBytes(order: img.ChannelOrder.rgb);
  final n = width * height;
  final out = Float32List(3 * n);
  for (var c = 0; c < 3; c++) {
    final m = mean[c], s = std[c];
    for (var i = 0; i < n; i++) {
      out[c * n + i] = (rgb[i * 3 + c] / 255.0 - m) / s;
    }
  }
  return out;
}

/// Shrinks to [maxDim] like segmentation-baseline/server_onnx.py's
/// resize_image_max_dim (2000 px: ~88 patches instead of ~430 on a 12 MP
/// photo). The backend uses PIL's Lanczos; the `image` package has none, so
/// `cubic`, its best filter.
DownscaledPhoto _downscaleAndDrop((int, int) r) {
  final (id, maxDim) = r;
  final full = _photos.remove(id) ?? (throw StateError('Photo $id is no longer held'));
  var result = full;
  final currentMax = max(full.width, full.height);
  if (maxDim > 0 && currentMax > maxDim) {
    final scale = maxDim / currentMax;
    result = img.copyResize(
      full,
      width: (full.width * scale).round(),
      height: (full.height * scale).round(),
      interpolation: img.Interpolation.cubic,
    );
  }
  return DownscaledPhoto(
    result.getBytes(order: img.ChannelOrder.rgb),
    result.width,
    result.height,
    full.width,
    full.height,
  );
}

bool _drop(int id) => _photos.remove(id) != null;
