import 'package:flutter/material.dart';

import '../logs/farm_log.dart';
import '../rules/rust_rules.dart';

String activityLabel(FarmActivity a) => switch (a) {
      FarmActivity.spray => 'Sprayed',
      FarmActivity.irrigate => 'Irrigated',
      FarmActivity.fertilise => 'Fertilised',
    };

IconData activityIcon(FarmActivity a) => switch (a) {
      FarmActivity.spray => Icons.sanitizer,
      FarmActivity.irrigate => Icons.water_drop,
      FarmActivity.fertilise => Icons.grass,
    };

String productLabel(FungicideOption p) => p.brands.isEmpty ? p.active : '${p.brands.join(' / ')} (${p.active})';

/// Asks when (and, for a spray, with what), then saves to [store].
/// Returns the saved entry, or null if cancelled.
Future<FarmLog?> showLogActivitySheet(
  BuildContext context, {
  required FarmActivity activity,
  required FarmLogStore store,
  List<FungicideOption> products = const [],
  String? scanId,
  DateTime Function() now = DateTime.now,
}) {
  return showModalBottomSheet<FarmLog>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _LogSheet(activity: activity, store: store, products: products, scanId: scanId, now: now),
  );
}

class _LogSheet extends StatefulWidget {
  final FarmActivity activity;
  final FarmLogStore store;
  final List<FungicideOption> products;
  final String? scanId;
  final DateTime Function() now;

  const _LogSheet({
    required this.activity,
    required this.store,
    required this.products,
    required this.scanId,
    required this.now,
  });

  @override
  State<_LogSheet> createState() => _LogSheetState();
}

class _LogSheetState extends State<_LogSheet> {
  static const _other = '';
  late final DateTime _today = DateUtils.dateOnly(widget.now());
  late DateTime _day = _today;
  String _product = _other;
  bool _saving = false;

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: _today.subtract(const Duration(days: 365)),
      lastDate: _today,
    );
    if (d != null) setState(() => _day = d);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    // Keep the time of day for today's entries so same-day order is right.
    final n = widget.now();
    final at = _day == _today ? n : DateTime(_day.year, _day.month, _day.day, 12);
    final saved = await widget.store.add(FarmLog(
      at: at,
      activity: widget.activity,
      productId: widget.activity == FarmActivity.spray && _product != _other ? _product : null,
      scanId: widget.scanId,
    ));
    if (mounted) Navigator.pop(context, saved);
  }

  String _dayText() {
    final diff = _today.difference(_day).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return '${_day.day}/${_day.month}/${_day.year}';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${activityLabel(widget.activity)}: when?', style: t.titleLarge),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              ChoiceChip(
                label: const Text('Today'),
                selected: _day == _today,
                onSelected: (_) => setState(() => _day = _today),
              ),
              ChoiceChip(
                label: const Text('Yesterday'),
                selected: _day == _today.subtract(const Duration(days: 1)),
                onSelected: (_) => setState(() => _day = _today.subtract(const Duration(days: 1))),
              ),
              ActionChip(
                avatar: const Icon(Icons.calendar_month, size: 18),
                label: Text(_day.isBefore(_today.subtract(const Duration(days: 1))) ? _dayText() : 'Other day'),
                onPressed: _pickDate,
              ),
            ]),
            if (widget.activity == FarmActivity.spray) ...[
              const SizedBox(height: 16),
              Text('Which fungicide?', style: t.titleMedium),
              RadioGroup<String>(
                groupValue: _product,
                onChanged: (v) => setState(() => _product = v ?? _other),
                child: Column(children: [
                  for (final p in widget.products)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: p.id,
                      title: Text(productLabel(p)),
                      subtitle: Text('FRAC group ${p.frac.join(' + ')}'),
                    ),
                  const RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: _other,
                    title: Text("Another one / don't know"),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 56,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: Text('Save: ${activityLabel(widget.activity).toLowerCase()} ${_dayText().toLowerCase()}',
                    style: const TextStyle(fontSize: 16)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
