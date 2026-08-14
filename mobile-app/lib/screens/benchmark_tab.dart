import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../benchmark/memory_benchmark.dart';
import '../services/memory_probe.dart';
import '../vision/classifier_models.dart';
import '../vision/rust_pipeline.dart';
import '../vision/segmentation_models.dart';

/// Research-grade memory measurement, as distinct from the live panel behind
/// the RAM badge. See MEMORY_METHODOLOGY.md -- the live panel is for
/// at-a-glance use, this is what produces numbers fit to cite.
class BenchmarkTab extends StatefulWidget {
  /// True while the app's own ViT/segmenter sessions are resident. The
  /// benchmark measures components against freshly-taken baselines, so
  /// anything already loaded inflates the baseline and (for the pipeline
  /// phase runs) would double-load the same models. Gated on this rather
  /// than silently producing wrong numbers.
  final ValueListenable<bool> visionModelsLoaded;

  /// Whichever classifier is currently active in the app-bar picker.
  /// Pipeline-phase runs (one per selected segmenter) use this classifier --
  /// isolated-component runs use whatever's checked in the classifier
  /// selector below instead, independent of this.
  final ClassifierModelId selectedClassifier;

  const BenchmarkTab({super.key, required this.visionModelsLoaded, required this.selectedClassifier});

  @override
  State<BenchmarkTab> createState() => _BenchmarkTabState();
}

class _BenchmarkTabState extends State<BenchmarkTab> {
  static const _samplePath = 'assets/samples/wheat2.jpg';

  final _probe = MemoryProbe();
  final _logs = <String>[];
  final _scrollController = ScrollController();
  final _selected = <SegmentationModelId>{...SegmentationModelId.values};
  final _selectedClassifiers = <ClassifierModelId>{...ClassifierModelId.values};

  int _repeats = 3;
  bool _includePipelinePhases = true;
  bool _downscaleTo2000 = true;
  bool _running = false;
  BenchmarkReport? _report;
  String? _exportPath;

  void _log(String message) {
    debugPrint('[Benchmark] $message');
    if (!mounted) return;
    setState(() => _logs.add(message));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    setState(() {
      _running = true;
      _logs.clear();
      _report = null;
      _exportPath = null;
    });
    try {
      final sample = await rootBundle.load(_samplePath);
      final benchmark = MemoryBenchmark(probe: _probe, maxDim: _downscaleTo2000 ? 2000 : 0);
      final report = await benchmark.run(
        models: SegmentationModelId.values.where(_selected.contains).toList(),
        sampleImage: sample.buffer.asUint8List(),
        repeats: _repeats,
        classifiers: ClassifierModelId.values.where(_selectedClassifiers.contains).toList(),
        pipelineClassifierId: widget.selectedClassifier,
        includePipelinePhases: _includePipelinePhases,
        onLog: _log,
      );
      if (!mounted) return;
      setState(() => _report = report);
    } catch (e, st) {
      _log('ERROR: $e');
      debugPrint('$st');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _export() async {
    final report = _report;
    if (report == null) return;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final stamp = report.startedAt.toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
      final jsonFile = File('${dir.path}/memory_benchmark_$stamp.json');
      final csvFile = File('${dir.path}/memory_benchmark_$stamp.csv');
      await jsonFile.writeAsString(MemoryProbe.encodeJson(report.toJson()));
      await csvFile.writeAsString(report.toCsv());
      await Clipboard.setData(ClipboardData(text: report.toCsv()));
      if (!mounted) return;
      setState(() => _exportPath = jsonFile.path);
      _log('Exported JSON + CSV to ${dir.path} (CSV also copied to clipboard)');
    } catch (e) {
      _log('Export failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.visionModelsLoaded,
      builder: (context, visionLoaded, _) {
        final blocked = visionLoaded;
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (blocked)
                Container(
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade100,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    'The app\'s ViT + segmenter sessions are still resident. They inflate '
                    'the measurement baseline, so benchmarking is disabled until they '
                    'unload (switch to the Gemma Chat tab and back here).',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              _ClassifierSelector(
                selected: _selectedClassifiers,
                enabled: !_running,
                onToggle: (id, on) =>
                    setState(() => on ? _selectedClassifiers.add(id) : _selectedClassifiers.remove(id)),
              ),
              const SizedBox(height: 4),
              Text(
                'Pipeline-phase runs use the currently active classifier '
                '(${classifierModelInfo(widget.selectedClassifier).displayName}, app-bar picker) -- '
                'isolated component runs above use whichever classifier(s) are checked.',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 8),
              _ModelSelector(
                selected: _selected,
                enabled: !_running,
                onToggle: (id, on) => setState(() => on ? _selected.add(id) : _selected.remove(id)),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Text('Repeats:'),
                  const SizedBox(width: 8),
                  DropdownButton<int>(
                    value: _repeats,
                    onChanged: _running ? null : (v) => setState(() => _repeats = v ?? 3),
                    items: const [1, 2, 3, 5]
                        .map((n) => DropdownMenuItem(value: n, child: Text('$n')))
                        .toList(),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Pipeline phases', style: TextStyle(fontSize: 13)),
                      value: _includePipelinePhases,
                      onChanged: _running
                          ? null
                          : (v) => setState(() => _includePipelinePhases = v ?? true),
                    ),
                  ),
                ],
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text(
                  'Downscale to 2000px (production default) — uncheck for native resolution',
                  style: TextStyle(fontSize: 12),
                ),
                value: _downscaleTo2000,
                onChanged:
                    _running ? null : (v) => setState(() => _downscaleTo2000 = v ?? true),
              ),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: (_running || blocked || _selected.isEmpty || _selectedClassifiers.isEmpty)
                          ? null
                          : _run,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Run benchmark'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: (_report == null || _running) ? null : _export,
                      icon: const Icon(Icons.download),
                      label: const Text('Export'),
                    ),
                  ),
                ],
              ),
              if (_running) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
              ],
              const SizedBox(height: 12),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_report != null) _ResultsTables(report: _report!),
                      if (_exportPath != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: SelectableText(
                            'Saved: $_exportPath',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ),
                      Container(
                        height: 240,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: ListView.builder(
                          controller: _scrollController,
                          itemCount: _logs.length,
                          itemBuilder: (context, i) => Text(
                            _logs[i],
                            style: const TextStyle(
                              color: Colors.greenAccent,
                              fontFamily: 'monospace',
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ClassifierSelector extends StatelessWidget {
  final Set<ClassifierModelId> selected;
  final bool enabled;
  final void Function(ClassifierModelId id, bool on) onToggle;

  const _ClassifierSelector({required this.selected, required this.enabled, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 0,
      children: classifierModels.map((m) {
        return FilterChip(
          label: Text(m.displayName, style: const TextStyle(fontSize: 12)),
          selected: selected.contains(m.id),
          onSelected: enabled ? (on) => onToggle(m.id, on) : null,
        );
      }).toList(),
    );
  }
}

class _ModelSelector extends StatelessWidget {
  final Set<SegmentationModelId> selected;
  final bool enabled;
  final void Function(SegmentationModelId id, bool on) onToggle;

  const _ModelSelector({required this.selected, required this.enabled, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 0,
      children: segmentationModels.map((m) {
        return FilterChip(
          label: Text(m.displayName, style: const TextStyle(fontSize: 12)),
          selected: selected.contains(m.id),
          onSelected: enabled ? (on) => onToggle(m.id, on) : null,
        );
      }).toList(),
    );
  }
}

class _ResultsTables extends StatelessWidget {
  final BenchmarkReport report;
  const _ResultsTables({required this.report});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Per component, isolated', style: Theme.of(context).textTheme.titleMedium),
        Text(
          'Native heap. "static" = weights resident while idle. "running +" = transient '
          'activation working set during inference at production batch sizes '
          '(segment group ${report.segmentGroupSize}, classify batch ${report.classifyBatchSize}), '
          'sampled every ${report.samplingIntervalMs} ms. "peak total" = both together, '
          'above an empty process — this is the figure that determines whether a model '
          'fits. "residual" = not returned after dispose.',
          style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            columnSpacing: 16,
            headingRowHeight: 32,
            dataRowMinHeight: 28,
            dataRowMaxHeight: 34,
            columns: const [
              DataColumn(label: Text('Component', style: TextStyle(fontSize: 12))),
              DataColumn(label: Text('Static MB', style: TextStyle(fontSize: 12))),
              DataColumn(label: Text('Running +MB', style: TextStyle(fontSize: 12))),
              DataColumn(label: Text('Peak total MB', style: TextStyle(fontSize: 12))),
              DataColumn(label: Text('RSS +MB', style: TextStyle(fontSize: 12))),
              DataColumn(label: Text('Residual', style: TextStyle(fontSize: 12))),
              DataColumn(label: Text('Infer ms', style: TextStyle(fontSize: 12))),
            ],
            rows: report.aggregates.map((a) {
              return DataRow(cells: [
                DataCell(Text(a.component, style: const TextStyle(fontSize: 12))),
                DataCell(Text(a.meanStaticMb.toStringAsFixed(1),
                    style: const TextStyle(fontSize: 12))),
                DataCell(Text('+${a.meanInferDeltaMb.toStringAsFixed(1)}',
                    style: const TextStyle(fontSize: 12))),
                DataCell(Text(a.meanPeakTotalMb.toStringAsFixed(1),
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                DataCell(Text('+${a.meanInferDeltaRssMb.toStringAsFixed(1)}',
                    style: const TextStyle(fontSize: 12))),
                DataCell(Text(a.meanResidualMb.toStringAsFixed(1),
                    style: const TextStyle(fontSize: 12))),
                DataCell(Text(a.meanInferMs.toStringAsFixed(0),
                    style: const TextStyle(fontSize: 12))),
              ]);
            }).toList(),
          ),
        ),
        if (report.pipelineRuns.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Pipeline phases', style: Theme.of(context).textTheme.titleMedium),
          Text(
            'Captured at ${report.samplingIntervalMs} ms resolution by the native sampler. '
            '"peak" is the phase\'s absolute native-heap high-water mark; "delta" is its '
            'rise above that phase\'s own entry value.',
            style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columnSpacing: 16,
              headingRowHeight: 32,
              dataRowMinHeight: 28,
              dataRowMaxHeight: 34,
              columns: const [
                DataColumn(label: Text('Classifier', style: TextStyle(fontSize: 12))),
                DataColumn(label: Text('Segmenter', style: TextStyle(fontSize: 12))),
                DataColumn(label: Text('Classify peak', style: TextStyle(fontSize: 12))),
                DataColumn(label: Text('Classify ms', style: TextStyle(fontSize: 12))),
                DataColumn(label: Text('Segment peak', style: TextStyle(fontSize: 12))),
                DataColumn(label: Text('Segment Δ', style: TextStyle(fontSize: 12))),
                DataColumn(label: Text('Segment ms', style: TextStyle(fontSize: 12))),
              ],
              rows: report.pipelineRuns.map((r) {
                final c = r.phase(RustPipeline.phaseClassify);
                final s = r.phase(RustPipeline.phaseSegment);
                String mb(int? kb) => kb == null ? '-' : (kb / 1024).toStringAsFixed(1);
                return DataRow(cells: [
                  DataCell(Text(r.classifierModel, style: const TextStyle(fontSize: 12))),
                  DataCell(Text(r.segmenterModel, style: const TextStyle(fontSize: 12))),
                  DataCell(Text(mb(c?.nativeHeapPeakKb), style: const TextStyle(fontSize: 12))),
                  DataCell(Text('${c?.durationMs ?? 0}', style: const TextStyle(fontSize: 12))),
                  DataCell(Text(mb(s?.nativeHeapPeakKb),
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold))),
                  DataCell(Text(mb(s?.nativeHeapDeltaKb), style: const TextStyle(fontSize: 12))),
                  DataCell(Text('${s?.durationMs ?? 0}', style: const TextStyle(fontSize: 12))),
                ]);
              }).toList(),
            ),
          ),
        ],
      ],
    );
  }
}
