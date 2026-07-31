import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One high-frequency memory sample, taken by the native sampler thread
/// (MainActivity.kt) and tagged with whatever pipeline phase was in effect
/// when it was taken.
///
/// Negative values mean "unavailable" (e.g. /proc/self/status could not be
/// parsed), never a real reading -- callers must filter rather than
/// average them in.
class MemorySample {
  final int tMs;
  final String phase;

  /// Bytes requested through malloc, via Debug.getNativeHeapAllocatedSize().
  /// The primary per-model signal: ONNX Runtime weights and arenas are
  /// native-heap allocations, so this tracks model residency without being
  /// diluted by shared library pages, the Dart heap, or the APK mapping.
  final int nativeHeapAllocKb;
  final int rssKb;

  /// Anonymous (non-file-backed) RSS. Model weights are anonymous; the APK
  /// mapping the ONNX assets are read from is file-backed. Tracking both
  /// separates those two effects.
  final int rssAnonKb;
  final int swapKb;

  const MemorySample({
    required this.tMs,
    required this.phase,
    required this.nativeHeapAllocKb,
    required this.rssKb,
    required this.rssAnonKb,
    required this.swapKb,
  });

  factory MemorySample.fromMap(Map<Object?, Object?> m) => MemorySample(
        tMs: (m['tMs'] as num?)?.toInt() ?? 0,
        phase: (m['phase'] as String?) ?? 'unknown',
        nativeHeapAllocKb: (m['nativeHeapAllocKb'] as num?)?.toInt() ?? -1,
        rssKb: (m['rssKb'] as num?)?.toInt() ?? -1,
        rssAnonKb: (m['rssAnonKb'] as num?)?.toInt() ?? -1,
        swapKb: (m['swapKb'] as num?)?.toInt() ?? -1,
      );

  Map<String, dynamic> toJson() => {
        'tMs': tMs,
        'phase': phase,
        'nativeHeapAllocKb': nativeHeapAllocKb,
        'rssKb': rssKb,
        'rssAnonKb': rssAnonKb,
        'swapKb': swapKb,
      };
}

/// A single on-demand snapshot including the expensive PSS figures.
///
/// PSS (proportional set size) is the figure to cite for overall process
/// cost -- unlike RSS it charges shared pages proportionally rather than in
/// full. Debug.getMemoryInfo() walks /proc/self/smaps and takes
/// milliseconds, so this is never taken inside the sampling loop.
class MemorySnapshot {
  final int nativeHeapAllocKb;
  final int rssKb;
  final int rssAnonKb;
  final int swapKb;
  final int totalPssKb;
  final int nativePssKb;
  final int dalvikPssKb;
  final int totalPrivateDirtyKb;
  final int graphicsKb;
  final int totalSwapPssKb;

  /// Non-null when the platform refused to supply PSS. The cheap metrics in
  /// this same snapshot are still valid -- PSS is fallible independently of
  /// them (see MainActivity.fullSnapshot).
  final String? pssError;

  const MemorySnapshot({
    required this.nativeHeapAllocKb,
    required this.rssKb,
    required this.rssAnonKb,
    required this.swapKb,
    required this.totalPssKb,
    required this.nativePssKb,
    required this.dalvikPssKb,
    required this.totalPrivateDirtyKb,
    required this.graphicsKb,
    required this.totalSwapPssKb,
    this.pssError,
  });

  static const unavailable = MemorySnapshot(
    nativeHeapAllocKb: -1,
    rssKb: -1,
    rssAnonKb: -1,
    swapKb: -1,
    totalPssKb: -1,
    nativePssKb: -1,
    dalvikPssKb: -1,
    totalPrivateDirtyKb: -1,
    graphicsKb: -1,
    totalSwapPssKb: -1,
  );

  /// Gated on a cheap metric, not on PSS: a platform that refuses PSS still
  /// yields usable native-heap and RSS figures, and the benchmark's primary
  /// metric is native heap.
  bool get isAvailable => rssKb >= 0 || nativeHeapAllocKb >= 0;

  bool get hasPss => totalPssKb >= 0;

  factory MemorySnapshot.fromMap(Map<Object?, Object?> m) => MemorySnapshot(
        nativeHeapAllocKb: (m['nativeHeapAllocKb'] as num?)?.toInt() ?? -1,
        rssKb: (m['rssKb'] as num?)?.toInt() ?? -1,
        rssAnonKb: (m['rssAnonKb'] as num?)?.toInt() ?? -1,
        swapKb: (m['swapKb'] as num?)?.toInt() ?? -1,
        totalPssKb: (m['totalPssKb'] as num?)?.toInt() ?? -1,
        nativePssKb: (m['nativePssKb'] as num?)?.toInt() ?? -1,
        dalvikPssKb: (m['dalvikPssKb'] as num?)?.toInt() ?? -1,
        totalPrivateDirtyKb: (m['totalPrivateDirtyKb'] as num?)?.toInt() ?? -1,
        graphicsKb: (m['graphicsKb'] as num?)?.toInt() ?? -1,
        totalSwapPssKb: (m['totalSwapPssKb'] as num?)?.toInt() ?? -1,
        pssError: m['pssError'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'nativeHeapAllocKb': nativeHeapAllocKb,
        'rssKb': rssKb,
        'rssAnonKb': rssAnonKb,
        'swapKb': swapKb,
        'totalPssKb': totalPssKb,
        'nativePssKb': nativePssKb,
        'dalvikPssKb': dalvikPssKb,
        'totalPrivateDirtyKb': totalPrivateDirtyKb,
        'graphicsKb': graphicsKb,
        'totalSwapPssKb': totalSwapPssKb,
      };
}

/// Aggregated statistics for all samples taken during one pipeline phase.
class PhaseStats {
  final String phase;
  final int sampleCount;
  final int durationMs;
  final int nativeHeapBaselineKb;
  final int nativeHeapPeakKb;
  final int nativeHeapMeanKb;
  final int rssBaselineKb;
  final int rssPeakKb;

  const PhaseStats({
    required this.phase,
    required this.sampleCount,
    required this.durationMs,
    required this.nativeHeapBaselineKb,
    required this.nativeHeapPeakKb,
    required this.nativeHeapMeanKb,
    required this.rssBaselineKb,
    required this.rssPeakKb,
  });

  /// Peak above this phase's own entry value -- "how much extra memory did
  /// this phase transiently need", which is the per-phase question the
  /// research needs answered. Not the same as the phase's absolute
  /// footprint, which is [nativeHeapPeakKb].
  int get nativeHeapDeltaKb => nativeHeapPeakKb - nativeHeapBaselineKb;
  int get rssDeltaKb => rssPeakKb - rssBaselineKb;

  Map<String, dynamic> toJson() => {
        'phase': phase,
        'sampleCount': sampleCount,
        'durationMs': durationMs,
        'nativeHeapBaselineKb': nativeHeapBaselineKb,
        'nativeHeapPeakKb': nativeHeapPeakKb,
        'nativeHeapMeanKb': nativeHeapMeanKb,
        'nativeHeapDeltaKb': nativeHeapDeltaKb,
        'rssBaselineKb': rssBaselineKb,
        'rssPeakKb': rssPeakKb,
        'rssDeltaKb': rssDeltaKb,
      };
}

/// Wraps the native memory sampler.
///
/// See MEMORY_METHODOLOGY.md for why measurement lives natively rather than
/// in Dart, what each metric does and doesn't capture, and the protocol
/// that produces citable numbers.
class MemoryProbe {
  static const _channel = MethodChannel('com.wheatagent/memory');

  /// Default 25 ms. A single patch-batch inference completes in well under
  /// the 500 ms the old Dart-side poll used, so peaks were previously
  /// missed outright; 25 ms resolves them.
  static const defaultIntervalMs = 25;

  bool _sampling = false;
  bool get isSampling => _sampling;

  Future<MemorySnapshot> snapshot() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('snapshot');
      if (raw == null) {
        debugPrint('[MemoryProbe] snapshot returned null');
        return MemorySnapshot.unavailable;
      }
      final snap = MemorySnapshot.fromMap(raw);
      if (snap.pssError != null) {
        debugPrint('[MemoryProbe] PSS unavailable (cheap metrics still valid): ${snap.pssError}');
      }
      return snap;
    } catch (e) {
      // Logged rather than silently swallowed: an unavailable probe silently
      // degrading to "-1 everywhere" was previously indistinguishable from a
      // device that genuinely can't report, which made diagnosis guesswork.
      debugPrint('[MemoryProbe] snapshot failed: $e');
      return MemorySnapshot.unavailable;
    }
  }

  Future<void> startSampling({int intervalMs = defaultIntervalMs, int maxSamples = 20000}) async {
    try {
      await _channel.invokeMethod('startSampling', {
        'intervalMs': intervalMs,
        'maxSamples': maxSamples,
      });
      _sampling = true;
    } on PlatformException {
      _sampling = false;
    } on MissingPluginException {
      _sampling = false;
    }
  }

  Future<List<MemorySample>> stopSampling() async {
    if (!_sampling) return const [];
    _sampling = false;
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('stopSampling');
      if (raw == null) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(MemorySample.fromMap)
          .toList(growable: false);
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  /// Tags subsequent samples with [phase]. Cheap (a single volatile write
  /// natively), so it's safe to call at stage boundaries inside the
  /// pipeline's hot path.
  Future<void> setPhase(String phase) async {
    try {
      await _channel.invokeMethod('setPhase', {'phase': phase});
    } on PlatformException {
      // Phase tagging is diagnostic -- never fail a pipeline run over it.
    } on MissingPluginException {
      // Ditto.
    }
  }

  /// Groups samples by phase. Phases are reported in the order they were
  /// first seen, and samples for a phase entered more than once are pooled,
  /// since each pipeline phase is one logical stage regardless of how many
  /// batches ran inside it.
  ///
  /// Duration is summed over *contiguous* runs of a phase rather than taken
  /// as last-minus-first. A phase that appears more than once
  /// non-contiguously would otherwise report a span covering everything in
  /// between it — which is how "overlay" once came back as 48 s for a stage
  /// that actually takes about one.
  static List<PhaseStats> analyzePhases(List<MemorySample> samples) {
    if (samples.isEmpty) return const [];

    final order = <String>[];
    final byPhase = <String, List<MemorySample>>{};
    final durationMs = <String, int>{};

    var segmentStart = 0;
    for (var i = 0; i < samples.length; i++) {
      final s = samples[i];
      if (!byPhase.containsKey(s.phase)) {
        order.add(s.phase);
        byPhase[s.phase] = [];
        durationMs[s.phase] = 0;
      }
      byPhase[s.phase]!.add(s);

      final isLast = i == samples.length - 1;
      final phaseChanges = !isLast && samples[i + 1].phase != s.phase;
      if (phaseChanges || isLast) {
        durationMs[s.phase] = durationMs[s.phase]! + (s.tMs - samples[segmentStart].tMs);
        segmentStart = i + 1;
      }
    }

    final out = <PhaseStats>[];
    for (final phase in order) {
      final group = byPhase[phase]!;
      final heap = group.map((s) => s.nativeHeapAllocKb).where((v) => v >= 0).toList();
      final rss = group.map((s) => s.rssKb).where((v) => v >= 0).toList();
      if (heap.isEmpty || rss.isEmpty) continue;
      out.add(PhaseStats(
        phase: phase,
        sampleCount: group.length,
        durationMs: durationMs[phase]!,
        nativeHeapBaselineKb: heap.first,
        nativeHeapPeakKb: heap.reduce((a, b) => a > b ? a : b),
        nativeHeapMeanKb: heap.reduce((a, b) => a + b) ~/ heap.length,
        rssBaselineKb: rss.first,
        rssPeakKb: rss.reduce((a, b) => a > b ? a : b),
      ));
    }
    return out;
  }

  static String samplesToCsv(List<MemorySample> samples) {
    final b = StringBuffer('t_ms,phase,native_heap_alloc_kb,rss_kb,rss_anon_kb,swap_kb\n');
    for (final s in samples) {
      b.writeln('${s.tMs},${s.phase},${s.nativeHeapAllocKb},${s.rssKb},${s.rssAnonKb},${s.swapKb}');
    }
    return b.toString();
  }

  static String phasesToCsv(List<PhaseStats> phases) {
    final b = StringBuffer(
        'phase,samples,duration_ms,heap_baseline_kb,heap_peak_kb,heap_mean_kb,heap_delta_kb,rss_baseline_kb,rss_peak_kb,rss_delta_kb\n');
    for (final p in phases) {
      b.writeln('${p.phase},${p.sampleCount},${p.durationMs},${p.nativeHeapBaselineKb},'
          '${p.nativeHeapPeakKb},${p.nativeHeapMeanKb},${p.nativeHeapDeltaKb},'
          '${p.rssBaselineKb},${p.rssPeakKb},${p.rssDeltaKb}');
    }
    return b.toString();
  }

  static String encodeJson(Object? value) => const JsonEncoder.withIndent('  ').convert(value);
}
