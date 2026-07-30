import 'package:flutter/material.dart';

import '../services/battery_monitor.dart';
import '../services/memory_monitor.dart';

/// Bottom sheet opened by tapping the app bar's RAM badge. Shows the
/// whole-process current/peak RSS (same numbers as the badge), a
/// per-component breakdown (ViT classifier, DCFM segmenter, Gemma,
/// EmbeddingGemma/RAG -- whichever have loaded so far this session), and a
/// live instantaneous battery current/voltage/power reading.
///
/// The battery reading is a whole-device signal, not per-component --
/// there's no live in-app way to attribute power draw to a specific model
/// the way the memory breakdown attributes RSS. Rigorous per-model power
/// numbers require an offline Perfetto trace + Wattson analysis (see
/// Status.md); this is a live "what's the device drawing right now" at a
/// glance, useful while manually exercising one model at a time.
class MemoryDetailSheet extends StatefulWidget {
  final MemoryMonitor memory;
  const MemoryDetailSheet({super.key, required this.memory});

  @override
  State<MemoryDetailSheet> createState() => _MemoryDetailSheetState();
}

class _MemoryDetailSheetState extends State<MemoryDetailSheet> {
  final _battery = BatteryMonitor();

  @override
  void initState() {
    super.initState();
    _battery.start();
  }

  @override
  void dispose() {
    _battery.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.3,
      maxChildSize: 0.9,
      expand: false,
      builder: (context, scrollController) {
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
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: Listenable.merge([
                widget.memory.currentMb,
                widget.memory.peakMb,
              ]),
              builder: (context, _) => Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      label: 'Current (whole process)',
                      value: '${widget.memory.currentMb.value.toStringAsFixed(0)} MB',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _StatTile(
                      label: 'Peak this session',
                      value: '${widget.memory.peakMb.value.toStringAsFixed(0)} MB',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'By component',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'RSS delta measured immediately before/after each component loads. '
              'An approximation, not exact per-allocation accounting. Shows 0 '
              'for anything not loaded yet this session.',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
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
  const _StatTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade700)),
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
