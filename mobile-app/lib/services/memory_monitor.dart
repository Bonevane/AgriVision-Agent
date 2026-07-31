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
/// immediately before and after each one loads. This delta-at-load-time
/// approach is only trustworthy the first time a given label is measured
/// from a clean state — Android's native allocator (Scudo) doesn't
/// necessarily return a disposed component's pages to the OS immediately,
/// so re-measuring a *second* segmenter loaded right after disposing a
/// first one has its "before" snapshot polluted by not-yet-reclaimed
/// memory from the one that was just freed. [trackLoad] freezes each
/// label's very first measurement rather than overwriting it on later
/// reloads, since the later ones aren't more accurate, just differently
/// wrong. [liveAboveIdleMb] is the metric that stays correct regardless:
/// it doesn't depend on any disposal having actually released memory, only
/// on RSS being read live, which it always is.
class MemoryMonitor {
  final ValueNotifier<double> currentMb = ValueNotifier(0);
  final ValueNotifier<double> peakMb = ValueNotifier(0);

  /// Whole-process RSS at [start], before anything (ViT, segmenter, Gemma,
  /// RAG) has loaded this session — the baseline [liveAboveIdleMb] is
  /// measured against.
  final ValueNotifier<double> idleMb = ValueNotifier(0);

  /// label -> first-ever-measured RSS delta (MB) attributed to that
  /// component. Exposed as an unmodifiable view; mutate only via
  /// [trackLoad]/[markUnloaded]. Frozen after the first successful
  /// measurement per label -- see class doc for why.
  final ValueNotifier<Map<String, double>> componentMb = ValueNotifier(const {});

  final Set<String> _measuredLabels = {};
  // label -> first-ever-measured delta, kept separately from componentMb so
  // markUnloaded zeroing the *displayed* value doesn't destroy the frozen
  // measurement -- it needs to survive to be redisplayed on the next reload
  // of the same label, without re-measuring (see trackLoad's doc).
  final Map<String, double> _frozenMb = {};
  Timer? _timer;

  void start({Duration interval = const Duration(milliseconds: 500)}) {
    _timer?.cancel();
    _sample();
    idleMb.value = currentMb.value;
    _timer = Timer.periodic(interval, (_) => _sample());
  }

  void _sample() {
    final mb = ProcessInfo.currentRss / (1024 * 1024);
    currentMb.value = mb;
    if (mb > peakMb.value) peakMb.value = mb;
  }

  /// Live, always-accurate "how much RSS is resident right now beyond the
  /// pre-load idle baseline" -- unlike the [componentMb] breakdown, this
  /// doesn't rely on any previously-disposed component's memory having
  /// actually been returned to the OS, so it can't be thrown off by
  /// allocator retention the way a delta-at-load-time measurement can.
  double get liveAboveIdleMb => (currentMb.value - idleMb.value).clamp(0, double.infinity);

  /// Wraps a component's async load call, attributing the RSS delta it
  /// caused to [label] -- but only records it the first time [label] is
  /// seen. Subsequent loads of the same label (e.g. re-selecting a
  /// segmentation model you'd already used once this session) still run
  /// [loadFn], just without re-measuring, since by then the "before"
  /// snapshot is no longer clean (see class doc). If the first delta comes
  /// out negative (something else freed memory concurrently, or the OS
  /// reclaimed pages), it's clamped to 0 rather than showing a confusing
  /// negative "usage".
  Future<T> trackLoad<T>(String label, Future<T> Function() loadFn) async {
    final firstTime = _measuredLabels.add(label);
    final before = ProcessInfo.currentRss;
    final result = await loadFn();
    if (firstTime) {
      final after = ProcessInfo.currentRss;
      final deltaMb = (after - before) / (1024 * 1024);
      _frozenMb[label] = deltaMb < 0 ? 0 : deltaMb;
    }
    // Redisplay the frozen first-measurement on every load, including
    // reloads that skipped re-measuring above -- otherwise a prior
    // markUnloaded's 0 would stick even though the component is loaded
    // again.
    _setComponent(label, _frozenMb[label] ?? 0);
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
