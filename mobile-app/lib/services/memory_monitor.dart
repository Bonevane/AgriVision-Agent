import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Polls the process's resident set size (RSS) — real OS-level memory
/// usage covering the Dart heap, the Java/Dalvik heap, and native
/// allocations (e.g. ONNX Runtime's direct ByteBuffers), since Flutter's
/// Dart VM and the Android runtime share a single Linux process.
///
/// Also attributes memory to individual components (ViT classifier, DCFM
/// segmenter, Gemma, EmbeddingGemma/RAG) by sampling whole-process RSS
/// immediately before and after each one loads — an approximation (nothing
/// else should be allocating concurrently during a load call, but this
/// isn't a hard guarantee the way a real per-allocator accounting would
/// be), not a precise per-allocation breakdown. Good enough to answer "what
/// is actually using the memory" at a glance, which nothing in the app
/// could answer before this.
class MemoryMonitor {
  final ValueNotifier<double> currentMb = ValueNotifier(0);
  final ValueNotifier<double> peakMb = ValueNotifier(0);

  /// label -> last-measured RSS delta (MB) attributed to that component.
  /// Exposed as an unmodifiable view; mutate only via [trackLoad]/[markUnloaded].
  final ValueNotifier<Map<String, double>> componentMb = ValueNotifier(const {});

  Timer? _timer;

  void start({Duration interval = const Duration(milliseconds: 500)}) {
    _timer?.cancel();
    _sample();
    _timer = Timer.periodic(interval, (_) => _sample());
  }

  void _sample() {
    final mb = ProcessInfo.currentRss / (1024 * 1024);
    currentMb.value = mb;
    if (mb > peakMb.value) peakMb.value = mb;
  }

  /// Wraps a component's async load call, attributing the RSS delta it
  /// caused to [label]. If the delta comes out negative (something else
  /// freed memory concurrently, or the OS reclaimed pages), it's clamped to
  /// 0 rather than showing a confusing negative "usage".
  Future<T> trackLoad<T>(String label, Future<T> Function() loadFn) async {
    final before = ProcessInfo.currentRss;
    final result = await loadFn();
    final after = ProcessInfo.currentRss;
    final deltaMb = (after - before) / (1024 * 1024);
    _setComponent(label, deltaMb < 0 ? 0 : deltaMb);
    return result;
  }

  /// Call after disposing a component so the breakdown reflects that its
  /// memory has been freed, without needing to re-measure the exact drop.
  void markUnloaded(String label) => _setComponent(label, 0);

  void _setComponent(String label, double mb) {
    componentMb.value = {...componentMb.value, label: mb};
  }

  void dispose() => _timer?.cancel();
}
