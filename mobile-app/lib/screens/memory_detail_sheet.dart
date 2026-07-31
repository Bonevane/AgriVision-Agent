import 'dart:async';

import 'package:flutter/material.dart';

import '../services/battery_monitor.dart';
import '../services/memory_monitor.dart';
import '../services/memory_probe.dart';

/// Bottom sheet opened by tapping the app bar's RAM badge.
///
/// This is a live at-a-glance view, NOT a measurement instrument. Numbers
/// intended for publication come from the Benchmark tab, which runs a
/// controlled protocol (isolation, fresh baselines, repeats, release
/// verification). See MEMORY_METHODOLOGY.md for why that distinction
/// matters and what each metric below does and doesn't capture.
class MemoryDetailSheet extends StatefulWidget {
  final MemoryMonitor memory;
  const MemoryDetailSheet({super.key, required this.memory});

  @override
  State<MemoryDetailSheet> createState() => _MemoryDetailSheetState();
}

class _MemoryDetailSheetState extends State<MemoryDetailSheet> {
  final _battery = BatteryMonitor();
  final _probe = MemoryProbe();

  MemorySnapshot _snapshot = MemorySnapshot.unavailable;
  Timer? _snapshotTimer;

  @override
  void initState() {
    super.initState();
    _battery.start();
    _refreshSnapshot();
    // 1 s, not the 25 ms the native sampler uses: snapshot() includes
    // Debug.getMemoryInfo(), which walks /proc/self/smaps and costs
    // milliseconds. Fine on demand, not safe to poll hard.
    _snapshotTimer = Timer.periodic(const Duration(seconds: 1), (_) => _refreshSnapshot());
  }

  Future<void> _refreshSnapshot() async {
    final s = await _probe.snapshot();
    if (!mounted) return;
    setState(() => _snapshot = s);
  }

  @override
  void dispose() {
    _snapshotTimer?.cancel();
    _battery.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.7,
      minChildSize: 0.3,
      maxChildSize: 0.95,
      expand: false,
      builder: (context, scrollController) {
        final s = _snapshot;
        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: Colors.grey.shade400,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text('Memory', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Live view only. For citable per-model numbers use the Benchmark tab '
              '(controlled protocol: isolation, fresh baselines, repeats, release checks).',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 12),
            if (!s.isAvailable)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('Native memory probe unavailable on this build.'),
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      label: s.hasPss
                          ? 'Total PSS — cite this one'
                          : 'Total PSS — restricted on this OS',
                      value: s.hasPss ? '${(s.totalPssKb / 1024).toStringAsFixed(0)} MB' : 'n/a',
                      emphasise: s.hasPss,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _StatTile(
                      label: 'Native heap alloc (ONNX weights/arenas)',
                      value: '${(s.nativeHeapAllocKb / 1024).toStringAsFixed(0)} MB',
                      emphasise: true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      label: 'RSS (overstates: shared pages at full weight)',
                      value: '${(s.rssKb / 1024).toStringAsFixed(0)} MB',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _StatTile(
                      label: 'RSS anon (weights, excl. file-backed APK)',
                      value: '${(s.rssAnonKb / 1024).toStringAsFixed(0)} MB',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      label: 'Swapped out (excluded from RSS)',
                      value: '${(s.swapKb / 1024).toStringAsFixed(0)} MB',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _StatTile(
                      label: 'Graphics',
                      value: s.graphicsKb < 0
                          ? 'n/a'
                          : '${(s.graphicsKb / 1024).toStringAsFixed(0)} MB',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'PSS and RSS differ because RSS charges every shared page in full. '
                'Swapped-out pages are counted in neither RSS figure, so RSS can '
                'understate demand at the same time as it overstates footprint — which '
                'is why the old RSS-only panel could not be trusted in either direction.',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
            ],
            const SizedBox(height: 16),
            ListenableBuilder(
              listenable: widget.memory.peakMb,
              builder: (context, _) => _StatTile(
                label: 'Peak RSS this session (500 ms poll — misses short spikes)',
                value: '${widget.memory.peakMb.value.toStringAsFixed(0)} MB',
              ),
            ),
            const Divider(height: 32),
            Text('Load-time deltas', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'INDICATIVE ONLY — do not cite. RSS delta across each component\'s first '
              'load this session. Reliable only for the first component loaded into a '
              'clean process: afterwards, Android\'s allocator may not have returned a '
              'disposed component\'s pages, so the next "before" reading is already '
              'polluted. Kept for components the Benchmark tab does not cover '
              '(Gemma, RAG). For the segmenters and the ViT, use the Benchmark tab.',
              style: TextStyle(fontSize: 11, color: Colors.orange.shade900),
            ),
            const SizedBox(height: 8),
            ListenableBuilder(
              listenable: widget.memory.componentMb,
              builder: (context, _) {
                final entries = widget.memory.componentMb.value.entries.toList()
                  ..sort((a, b) => b.value.compareTo(a.value));
                if (entries.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Nothing loaded yet this session.'),
                  );
                }
                return Column(
                  children: entries
                      .map((e) => _ComponentRow(label: e.key, mb: e.value))
                      .toList(),
                );
              },
            ),
            const Divider(height: 32),
            Text('Power (live)', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Whole-device instantaneous battery draw via Android\'s '
              'BatteryManager -- not attributed to a specific model. For '
              'rigorous per-model power numbers, see the Perfetto/Wattson '
              'methodology in Status.md.',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 8),
            ListenableBuilder(
              listenable: _battery.latest,
              builder: (context, _) {
                final sample = _battery.latest.value;
                if (!sample.isAvailable) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Battery stats unavailable on this device.'),
                  );
                }
                return Row(
                  children: [
                    Expanded(
                      child: _StatTile(
                        label: 'Power draw',
                        value: '${sample.powerMw.toStringAsFixed(0)} mW',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _StatTile(
                        label: 'Current',
                        value: '${(sample.currentUa / 1000).toStringAsFixed(0)} mA',
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _StatTile(
                        label: 'Battery',
                        value: '${sample.levelPercent}%',
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasise;
  const _StatTile({required this.label, required this.value, this.emphasise = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: emphasise ? Colors.green.shade50 : Colors.grey.shade100,
        borderRadius: BorderRadius.circular(10),
        border: emphasise ? Border.all(color: Colors.green.shade200) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          Text(label, style: TextStyle(fontSize: 10, color: Colors.grey.shade700)),
        ],
      ),
    );
  }
}

class _ComponentRow extends StatelessWidget {
  final String label;
  final double mb;
  const _ComponentRow({required this.label, required this.mb});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            mb <= 0 ? 'not loaded' : '${mb.toStringAsFixed(0)} MB',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: mb <= 0 ? Colors.grey : null,
            ),
          ),
        ],
      ),
    );
  }
}
