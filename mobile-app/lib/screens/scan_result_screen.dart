import 'dart:io';

import 'package:flutter/material.dart';

import '../logs/farm_log.dart';
import '../rules/rust_rules.dart';
import '../scan/scan_record.dart';
import 'rust_advice_card.dart';

/// One scan's result: photo (with the rust mask for stripe rust), what it is,
/// how bad, and the advice. Opened right after a scan and from history.
class ScanResultScreen extends StatefulWidget {
  final ScanRecord record;
  final Future<void> Function()? onDelete;
  final RustRules? rules;
  final void Function(String cropStage, String variety)? onContextChanged;
  final FarmLogStore? logs;

  const ScanResultScreen({
    super.key,
    required this.record,
    this.onDelete,
    this.rules,
    this.onContextChanged,
    this.logs,
  });

  @override
  State<ScanResultScreen> createState() => _ScanResultScreenState();
}

class _ScanResultScreenState extends State<ScanResultScreen> {
  bool _showMask = true;

  ScanRecord get r => widget.record;

  Future<void> _confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this scan?'),
        content: const Text('The photo and result will be removed from this phone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await widget.onDelete?.call();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final imagePath = _showMask && r.overlayPath != null ? r.overlayPath! : r.photoPath;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan result'),
        actions: [
          if (widget.onDelete != null)
            IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete', onPressed: _confirmDelete),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (r.dummyModel)
            const _Banner(
              icon: Icons.science_outlined,
              text: 'Test build: the crop check is not trained yet, so only wheat stripe rust is checked.',
            ),
          AspectRatio(
            aspectRatio: 4 / 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                color: Colors.black,
                child: Image.file(File(imagePath), fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image, color: Colors.white54))),
              ),
            ),
          ),
          if (r.overlayPath != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show rust in red'),
              value: _showMask,
              onChanged: (v) => setState(() => _showMask = v),
            ),
          const SizedBox(height: 12),
          Text(_headline(), style: theme.textTheme.headlineSmall),
          Text(r.labelUr, textDirection: TextDirection.rtl, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(_subline(), style: theme.textTheme.bodySmall),
          const SizedBox(height: 16),
          if (r.kind == ScanKind.rust) _RustCard(record: r),
          if (r.kind == ScanKind.rust && widget.rules != null) ...[
            const SizedBox(height: 8),
            RustAdviceCard(
              record: r,
              rules: widget.rules!,
              onContextChanged: widget.onContextChanged,
              logs: widget.logs,
            ),
          ],
          if (r.kind == ScanKind.other) _AdviceCard(record: r),
        ],
      ),
    );
  }

  String _headline() {
    if (r.kind == ScanKind.rust && (r.rustPercent ?? 0) == 0) return 'No stripe rust found';
    return r.labelEn;
  }

  String _subline() {
    final parts = <String>[
      _date(r.createdAt),
      if (!r.dummyModel) '${(r.confidence * 100).round()}% sure',
      if (r.hasLocation) '${r.lat!.toStringAsFixed(4)}, ${r.lon!.toStringAsFixed(4)}',
    ];
    return parts.join('  ·  ');
  }
}

String _date(DateTime d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.day} ${_months[d.month - 1]} ${d.year}, ${two(d.hour)}:${two(d.minute)}';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

class _RustCard extends StatelessWidget {
  final ScanRecord record;
  const _RustCard({required this.record});

  @override
  Widget build(BuildContext context) {
    final pct = record.rustPercent ?? 0;
    final color = severityColor(record.severityLevel);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: _Stat(label: 'Leaf area with rust', value: '${pct.toStringAsFixed(1)}%')),
                Expanded(child: _Stat(label: 'Severity', value: record.severityLevel ?? '-', color: color)),
                Expanded(child: _Stat(label: 'Cobb score', value: record.cobbLabel ?? '-')),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: (pct / 100).clamp(0, 1), minHeight: 8, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdviceCard extends StatelessWidget {
  final ScanRecord record;
  const _AdviceCard({required this.record});

  @override
  Widget build(BuildContext context) {
    final hasAdvice = record.adviceEn.isNotEmpty;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('What to do', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(hasAdvice
                ? record.adviceEn
                : 'No advice written for this problem yet. Ask the Advisor tab or your local extension officer.'),
            if (record.adviceUr.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(record.adviceUr, textDirection: TextDirection.rtl),
            ],
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;
  const _Stat({required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value, style: t.titleLarge?.copyWith(color: color, fontWeight: FontWeight.w600)),
        Text(label, style: t.bodySmall),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Banner({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: cs.tertiaryContainer, borderRadius: BorderRadius.circular(8)),
      child: Row(children: [
        Icon(icon, color: cs.onTertiaryContainer),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(color: cs.onTertiaryContainer))),
      ]),
    );
  }
}

Color severityColor(String? level) => switch (level) {
      'HEALTHY' => Colors.green.shade700,
      'TRACE' || 'VERY LOW' => Colors.lightGreen.shade800,
      'LOW' => Colors.amber.shade800,
      'MODERATE' => Colors.orange.shade800,
      'HIGH' || 'VERY HIGH' || 'SEVERE' => Colors.red.shade700,
      _ => Colors.grey,
    };
