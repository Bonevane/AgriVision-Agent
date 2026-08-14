import 'dart:math';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../services/memory_probe.dart';
import '../vision/classifier_models.dart';
import '../vision/patch_grid.dart';
import '../vision/rust_pipeline.dart';
import '../vision/segmentation_models.dart';

/// One isolated measurement of a single component: static weight residency,
/// transient inference cost, and release behaviour.
///
/// The distinction between [staticHeapKb] and [inferencePeakHeapKb] is the
/// whole point of this class. Loading a model resident is cheap; running it
/// is not. DCFM's ONNX asset is 18.9 MB and it loads for ~22 MB, but its
/// co-saliency computation over a group of 12 patches allocates a far larger
/// transient activation working set. A benchmark that only measured load
/// would report DCFM as one of the cheaper models, which is the opposite of
/// how it behaves in use.
class ComponentMeasurement {
  final String component;
  final int run;

  final int baselineHeapKb;
  final int loadedHeapKb;
  final int afterDisposeHeapKb;

  /// Absolute high-water marks observed while inference was actually
  /// running, sampled natively at [MemoryBenchmark.samplingIntervalMs].
  /// -1 when no inference was run for this component.
  final int inferPeakHeapKb;
  final int inferPeakRssKb;
  final int loadedRssKb;

  final int baselinePssKb;
  final int loadedPssKb;
  final int loadMs;
  final int inferMs;

  const ComponentMeasurement({
    required this.component,
    required this.run,
    required this.baselineHeapKb,
    required this.loadedHeapKb,
    required this.afterDisposeHeapKb,
    required this.inferPeakHeapKb,
    required this.inferPeakRssKb,
    required this.loadedRssKb,
    required this.baselinePssKb,
    required this.loadedPssKb,
    required this.loadMs,
    required this.inferMs,
  });

  /// Weights + session structures held resident once loaded, idle.
  int get staticHeapKb => loadedHeapKb - baselineHeapKb;

  /// Transient allocation on top of the loaded weights, i.e. the activation
  /// working set the model needs *while running*.
  int get inferDeltaHeapKb => inferPeakHeapKb < 0 ? -1 : inferPeakHeapKb - loadedHeapKb;

  /// Total cost of having this model resident and running, above a process
  /// with nothing loaded. This is the number that matters for whether a
  /// model fits on a device.
  int get peakTotalHeapKb => inferPeakHeapKb < 0 ? staticHeapKb : inferPeakHeapKb - baselineHeapKb;

  int get inferDeltaRssKb => inferPeakRssKb < 0 ? -1 : inferPeakRssKb - loadedRssKb;

  int get residualHeapKb => afterDisposeHeapKb - baselineHeapKb;
  int get loadDeltaPssKb => loadedPssKb - baselinePssKb;

  Map<String, dynamic> toJson() => {
        'component': component,
        'run': run,
        'baselineHeapKb': baselineHeapKb,
        'loadedHeapKb': loadedHeapKb,
        'afterDisposeHeapKb': afterDisposeHeapKb,
        'staticHeapKb': staticHeapKb,
        'inferPeakHeapKb': inferPeakHeapKb,
        'inferDeltaHeapKb': inferDeltaHeapKb,
        'peakTotalHeapKb': peakTotalHeapKb,
        'loadedRssKb': loadedRssKb,
        'inferPeakRssKb': inferPeakRssKb,
        'inferDeltaRssKb': inferDeltaRssKb,
        'residualHeapKb': residualHeapKb,
        'loadDeltaPssKb': loadDeltaPssKb,
        'loadMs': loadMs,
        'inferMs': inferMs,
      };
}

class AggregateStats {
  final String component;
  final int runs;
  final double meanStaticMb;
  final double sdStaticMb;
  final double meanInferDeltaMb;
  final double meanPeakTotalMb;
  final double maxPeakTotalMb;
  final double meanInferDeltaRssMb;
  final double meanResidualMb;
  final double meanLoadMs;
  final double meanInferMs;

  const AggregateStats({
    required this.component,
    required this.runs,
    required this.meanStaticMb,
    required this.sdStaticMb,
    required this.meanInferDeltaMb,
    required this.meanPeakTotalMb,
    required this.maxPeakTotalMb,
    required this.meanInferDeltaRssMb,
    required this.meanResidualMb,
    required this.meanLoadMs,
    required this.meanInferMs,
  });

  factory AggregateStats.from(String component, List<ComponentMeasurement> ms) {
    // fold with an explicit double seed rather than reduce: reduce on a
    // List<double> demands a (double,double)=>double combiner, so a
    // (num,num)=>num lambda passes static analysis against Iterable<num> and
    // then fails at runtime on the covariant list.
    double mean(Iterable<num> xs) =>
        xs.isEmpty ? 0 : xs.fold<double>(0, (a, b) => a + b) / xs.length;

    final staticMb = ms.map((m) => m.staticHeapKb / 1024.0).toList();
    final mStatic = mean(staticMb);
    final variance = staticMb.length < 2
        ? 0.0
        : staticMb.map((v) => (v - mStatic) * (v - mStatic)).fold<double>(0, (a, b) => a + b) /
            (staticMb.length - 1);
    final peaks = ms.map((m) => m.peakTotalHeapKb / 1024.0).toList();

    return AggregateStats(
      component: component,
      runs: ms.length,
      meanStaticMb: mStatic,
      sdStaticMb: sqrt(variance),
      meanInferDeltaMb: mean(ms.where((m) => m.inferDeltaHeapKb >= 0).map((m) => m.inferDeltaHeapKb / 1024.0)),
      meanPeakTotalMb: mean(peaks),
      maxPeakTotalMb: peaks.isEmpty ? 0 : peaks.reduce((a, b) => a > b ? a : b),
      meanInferDeltaRssMb:
          mean(ms.where((m) => m.inferDeltaRssKb >= 0).map((m) => m.inferDeltaRssKb / 1024.0)),
      meanResidualMb: mean(ms.map((m) => m.residualHeapKb / 1024.0)),
      meanLoadMs: mean(ms.map((m) => m.loadMs)),
      meanInferMs: mean(ms.map((m) => m.inferMs)),
    );
  }

  Map<String, dynamic> toJson() => {
        'component': component,
        'runs': runs,
        'meanStaticMb': meanStaticMb,
        'sdStaticMb': sdStaticMb,
        'meanInferDeltaMb': meanInferDeltaMb,
        'meanPeakTotalMb': meanPeakTotalMb,
        'maxPeakTotalMb': maxPeakTotalMb,
        'meanInferDeltaRssMb': meanInferDeltaRssMb,
        'meanResidualMb': meanResidualMb,
        'meanLoadMs': meanLoadMs,
        'meanInferMs': meanInferMs,
      };
}

class PipelineRunReport {
  final String classifierModel;
  final String segmenterModel;
  final List<PhaseStats> phases;
  final int totalMs;
  final int totalPatches;
  final int rustPatches;

  const PipelineRunReport({
    required this.classifierModel,
    required this.segmenterModel,
    required this.phases,
    required this.totalMs,
    required this.totalPatches,
    required this.rustPatches,
  });

  PhaseStats? phase(String name) {
    for (final p in phases) {
      if (p.phase == name) return p;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'classifierModel': classifierModel,
        'segmenterModel': segmenterModel,
        'totalMs': totalMs,
        'totalPatches': totalPatches,
        'rustPatches': rustPatches,
        'phases': phases.map((p) => p.toJson()).toList(),
      };
}

class BenchmarkReport {
  final DateTime startedAt;
  final int repeats;
  final int samplingIntervalMs;
  final int segmentGroupSize;
  final int classifyBatchSize;
  final int maxDim;
  final List<ComponentMeasurement> measurements;
  final List<AggregateStats> aggregates;
  final List<PipelineRunReport> pipelineRuns;

  const BenchmarkReport({
    required this.startedAt,
    required this.repeats,
    required this.samplingIntervalMs,
    required this.segmentGroupSize,
    required this.classifyBatchSize,
    required this.maxDim,
    required this.measurements,
    required this.aggregates,
    required this.pipelineRuns,
  });

  Map<String, dynamic> toJson() => {
        'startedAt': startedAt.toIso8601String(),
        'repeats': repeats,
        'samplingIntervalMs': samplingIntervalMs,
        'segmentGroupSize': segmentGroupSize,
        'classifyBatchSize': classifyBatchSize,
        'maxDim': maxDim == 0 ? 'native (no downscale)' : maxDim,
        'methodology': 'See MEMORY_METHODOLOGY.md. Primary metric is native heap allocation '
            '(Debug.getNativeHeapAllocatedSize). staticHeap = weights resident when idle; '
            'inferDelta = transient activation working set while running at the batch sizes '
            'the real pipeline uses; peakTotal = both together, above an empty process. '
            'PSS deltas are recorded but are too noisy at this magnitude to attribute per '
            'component. Debug build.',
        'measurements': measurements.map((m) => m.toJson()).toList(),
        'aggregates': aggregates.map((a) => a.toJson()).toList(),
        'pipelineRuns': pipelineRuns.map((r) => r.toJson()).toList(),
      };

  String toCsv() {
    final b = StringBuffer('component,runs,static_mb,sd_static_mb,infer_delta_mb,'
        'peak_total_mb,max_peak_total_mb,infer_delta_rss_mb,residual_mb,load_ms,infer_ms\n');
    for (final a in aggregates) {
      b.writeln('${a.component},${a.runs},${a.meanStaticMb.toStringAsFixed(2)},'
          '${a.sdStaticMb.toStringAsFixed(2)},${a.meanInferDeltaMb.toStringAsFixed(2)},'
          '${a.meanPeakTotalMb.toStringAsFixed(2)},${a.maxPeakTotalMb.toStringAsFixed(2)},'
          '${a.meanInferDeltaRssMb.toStringAsFixed(2)},${a.meanResidualMb.toStringAsFixed(2)},'
          '${a.meanLoadMs.toStringAsFixed(0)},${a.meanInferMs.toStringAsFixed(0)}');
    }
    if (pipelineRuns.isNotEmpty) {
      b.writeln();
      b.writeln('classifier_model,segmenter_model,phase,duration_ms,heap_baseline_mb,heap_peak_mb,heap_delta_mb,rss_peak_mb');
      for (final r in pipelineRuns) {
        for (final p in r.phases) {
          b.writeln('${r.classifierModel},${r.segmenterModel},${p.phase},${p.durationMs},'
              '${(p.nativeHeapBaselineKb / 1024).toStringAsFixed(1)},'
              '${(p.nativeHeapPeakKb / 1024).toStringAsFixed(1)},'
              '${(p.nativeHeapDeltaKb / 1024).toStringAsFixed(1)},'
              '${(p.rssPeakKb / 1024).toStringAsFixed(1)}');
        }
      }
    }
    return b.toString();
  }
}

class MemoryBenchmark {
  final MemoryProbe probe;
  final Duration settle;
  final int samplingIntervalMs;

  /// Patches per segmentation call. 12 matches RustPipeline's maxGroupSize,
  /// which is what DCFM's co-saliency actually receives in production --
  /// measuring at batch 1 would understate its activation cost by roughly an
  /// order of magnitude and misrepresent it as a cheap model.
  final int segmentGroupSize;

  /// Matches RustPipeline's classifyBatchSize.
  final int classifyBatchSize;

  /// Max image dimension before downscaling, matching RustPipeline.run()'s
  /// own parameter. 2000 matches the production default; 0 disables
  /// downscaling entirely (native resolution).
  final int maxDim;

  MemoryBenchmark({
    required this.probe,
    this.settle = const Duration(milliseconds: 700),
    this.samplingIntervalMs = MemoryProbe.defaultIntervalMs,
    this.segmentGroupSize = 12,
    this.classifyBatchSize = 8,
    this.maxDim = 2000,
  });

  Future<BenchmarkReport> run({
    required List<SegmentationModelId> models,
    required Uint8List? sampleImage,
    int repeats = 3,
    List<ClassifierModelId> classifiers = const [ClassifierModelId.vitBase],
    bool includePipelinePhases = true,
    // Which classifier the pipeline-phase runs use (one run per selected
    // segmenter, not a full classifier x segmenter cross product -- keeps
    // battery/time cost bounded for a device-based benchmark session).
    ClassifierModelId pipelineClassifierId = ClassifierModelId.vitBase,
    void Function(String message)? onLog,
  }) async {
    void log(String m) => onLog?.call(m);
    final startedAt = DateTime.now();
    final measurements = <ComponentMeasurement>[];

    List<img.Image>? patches;
    if (sampleImage != null) {
      log('Preparing representative patches from sample image...');
      patches = _preparePatches(sampleImage, max(segmentGroupSize, classifyBatchSize));
      log('Prepared ${patches.length} patches (224x224), '
          'segment group=$segmentGroupSize, classify batch=$classifyBatchSize, '
          'maxDim=${maxDim == 0 ? "native (no downscale)" : maxDim}');
    }

    for (final classifierId in classifiers) {
      final info = classifierModelInfo(classifierId);
      log('=== ${info.displayName}, isolated, $repeats run(s) ===');
      for (var i = 1; i <= repeats; i++) {
        final classifier = createClassifier(classifierId);
        final batch = patches?.take(classifyBatchSize).toList();
        final m = await _measureComponent(
          component: info.displayName,
          run: i,
          load: classifier.load,
          dispose: classifier.dispose,
          infer: batch == null ? null : () => classifier.classifyBatch(batch),
        );
        measurements.add(m);
        _logMeasurement(log, m);
      }
    }

    for (final id in models) {
      final info = segmentationModelInfo(id);
      log('=== ${info.displayName}, isolated, $repeats run(s) ===');
      for (var i = 1; i <= repeats; i++) {
        final seg = createSegmenter(id);
        final group = patches?.take(segmentGroupSize).toList();
        final m = await _measureComponent(
          component: info.displayName,
          run: i,
          load: seg.load,
          dispose: seg.dispose,
          infer: group == null ? null : () => seg.segmentGroup(group),
        );
        measurements.add(m);
        _logMeasurement(log, m);
      }
    }

    final byComponent = <String, List<ComponentMeasurement>>{};
    for (final m in measurements) {
      byComponent.putIfAbsent(m.component, () => []).add(m);
    }
    final aggregates =
        byComponent.entries.map((e) => AggregateStats.from(e.key, e.value)).toList(growable: false);

    final pipelineRuns = <PipelineRunReport>[];
    if (includePipelinePhases && sampleImage != null) {
      for (final id in models) {
        final info = segmentationModelInfo(id);
        log('=== ${info.displayName}, full pipeline w/ phase tagging ===');
        final r = await measurePipelinePhases(
          modelId: id,
          classifierId: pipelineClassifierId,
          imageBytes: sampleImage,
          onLog: (m) => log('  $m'),
        );
        pipelineRuns.add(r);
        final classify = r.phase(RustPipeline.phaseClassify);
        final segment = r.phase(RustPipeline.phaseSegment);
        log('  classify phase: peak ${_mb(classify?.nativeHeapPeakKb)} MB heap / '
            '${_mb(classify?.rssPeakKb)} MB RSS, ${classify?.durationMs ?? 0} ms');
        log('  segment  phase: peak ${_mb(segment?.nativeHeapPeakKb)} MB heap / '
            '${_mb(segment?.rssPeakKb)} MB RSS, ${segment?.durationMs ?? 0} ms');
      }
    }

    log('Done.');
    return BenchmarkReport(
      startedAt: startedAt,
      repeats: repeats,
      samplingIntervalMs: samplingIntervalMs,
      segmentGroupSize: segmentGroupSize,
      classifyBatchSize: classifyBatchSize,
      maxDim: maxDim,
      measurements: measurements,
      aggregates: aggregates,
      pipelineRuns: pipelineRuns,
    );
  }

  void _logMeasurement(void Function(String) log, ComponentMeasurement m) {
    log('  run ${m.run}: static ${(m.staticHeapKb / 1024).toStringAsFixed(1)} MB, '
        'running +${(m.inferDeltaHeapKb / 1024).toStringAsFixed(1)} MB '
        '(peak total ${(m.peakTotalHeapKb / 1024).toStringAsFixed(1)} MB), '
        'RSS +${(m.inferDeltaRssKb / 1024).toStringAsFixed(1)} MB, '
        'residual ${(m.residualHeapKb / 1024).toStringAsFixed(1)} MB, '
        'load ${m.loadMs} ms, infer ${m.inferMs} ms');
  }

  static String _mb(int? kb) => kb == null ? '?' : (kb / 1024).toStringAsFixed(1);

  /// Reproduces the pipeline's own preprocessing so the patches fed to the
  /// models here are the same size and provenance as in production: decode,
  /// downscale to [maxDim] (0 = native resolution, no downscale), then tile
  /// on the same 224/32 grid.
  List<img.Image> _preparePatches(Uint8List bytes, int count) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return const [];
    var image = decoded;
    final currentMax = max(image.width, image.height);
    if (maxDim > 0 && currentMax > maxDim) {
      final scale = maxDim / currentMax;
      image = img.copyResize(
        image,
        width: (image.width * scale).round(),
        height: (image.height * scale).round(),
        interpolation: img.Interpolation.cubic,
      );
    }
    final grid = createPatches(image, patchSize: 224, overlap: 32);
    return grid.patches.take(count).toList();
  }

  /// baseline -> load -> (sampled inference) -> dispose -> release check.
  Future<ComponentMeasurement> _measureComponent({
    required String component,
    required int run,
    required Future<void> Function() load,
    required Future<void> Function() dispose,
    Future<void> Function()? infer,
  }) async {
    await Future<void>.delayed(settle);
    final base = await probe.snapshot();

    final loadSw = Stopwatch()..start();
    await load();
    loadSw.stop();
    await Future<void>.delayed(settle);
    final loaded = await probe.snapshot();

    var peakHeap = -1;
    var peakRss = -1;
    var inferMs = 0;
    if (infer != null) {
      // Sampling spans only the inference call, so the high-water mark
      // attributed here cannot include load-time allocation.
      await probe.setPhase('infer:$component');
      await probe.startSampling(intervalMs: samplingIntervalMs);
      final inferSw = Stopwatch()..start();
      await infer();
      inferSw.stop();
      final samples = await probe.stopSampling();
      inferMs = inferSw.elapsedMilliseconds;

      for (final s in samples) {
        if (s.nativeHeapAllocKb > peakHeap) peakHeap = s.nativeHeapAllocKb;
        if (s.rssKb > peakRss) peakRss = s.rssKb;
      }
      // A short inference can finish inside one sampling interval; fall back
      // to the post-load reading rather than reporting a bogus -1 peak.
      if (peakHeap < 0) peakHeap = loaded.nativeHeapAllocKb;
      if (peakRss < 0) peakRss = loaded.rssKb;
    }

    await dispose();
    await Future<void>.delayed(settle);
    final after = await probe.snapshot();

    return ComponentMeasurement(
      component: component,
      run: run,
      baselineHeapKb: base.nativeHeapAllocKb,
      loadedHeapKb: loaded.nativeHeapAllocKb,
      afterDisposeHeapKb: after.nativeHeapAllocKb,
      inferPeakHeapKb: peakHeap,
      inferPeakRssKb: peakRss,
      loadedRssKb: loaded.rssKb,
      baselinePssKb: base.totalPssKb,
      loadedPssKb: loaded.totalPssKb,
      loadMs: loadSw.elapsedMilliseconds,
      inferMs: inferMs,
    );
  }

  Future<PipelineRunReport> measurePipelinePhases({
    required SegmentationModelId modelId,
    required Uint8List imageBytes,
    ClassifierModelId classifierId = ClassifierModelId.vitBase,
    void Function(String message)? onLog,
  }) async {
    final classifier = createClassifier(classifierId);
    final segmenter = createSegmenter(modelId);
    await classifier.load();
    await segmenter.load();
    await Future<void>.delayed(settle);

    await probe.startSampling(intervalMs: samplingIntervalMs);
    final sw = Stopwatch()..start();
    final pipeline = RustPipeline(classifier: classifier, segmenter: segmenter, probe: probe);
    final result = await pipeline.run(imageBytes, onLog: onLog, maxDim: maxDim);
    sw.stop();
    final samples = await probe.stopSampling();

    await classifier.dispose();
    await segmenter.dispose();

    return PipelineRunReport(
      classifierModel: classifierModelInfo(classifierId).displayName,
      segmenterModel: segmentationModelInfo(modelId).displayName,
      phases: MemoryProbe.analyzePhases(samples),
      totalMs: sw.elapsedMilliseconds,
      totalPatches: result.totalPatches,
      rustPatches: result.rustPatchCount,
    );
  }
}
