import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../l10n/app_localizations.dart';
import '../l10n/labels.dart';
import '../logs/farm_log.dart';
import '../rules/rust_rules.dart';
import '../ui/fasal_theme.dart';

// Knapsack spray, water, fertiliser (UX audit 9.2: no hand-sanitiser icon for spraying).
IconData activityIcon(FarmActivity a) => switch (a) {
      FarmActivity.spray => Symbols.sprinkler_rounded,
      FarmActivity.irrigate => Symbols.water_drop_rounded,
      FarmActivity.fertilise => Symbols.compost_rounded,
    };

/// Brand first (what the dealer sells), chemistry only when there is no brand (UX audit 9.3).
String productShortLabel(FungicideOption p) => p.brands.isEmpty ? p.active : p.brands.join(' / ');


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

  String _dayText(AppLocalizations l) {
    final diff = _today.difference(_day).inDays;
    if (diff == 0) return l.today;
    if (diff == 1) return l.yesterday;
    return formatDate(context, _day);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.activityWhen(l.activity(widget.activity)), style: t.titleLarge),
            const SizedBox(height: Space.l),
            Wrap(spacing: 8, children: [
              ChoiceChip(
                label: Text(l.today),
                selected: _day == _today,
                onSelected: (_) => setState(() => _day = _today),
              ),
              ChoiceChip(
                label: Text(l.yesterday),
                selected: _day == _today.subtract(const Duration(days: 1)),
                onSelected: (_) => setState(() => _day = _today.subtract(const Duration(days: 1))),
              ),
              ActionChip(
                avatar: const Icon(Symbols.calendar_month_rounded, size: 18),
                label: Text(_day.isBefore(_today.subtract(const Duration(days: 1))) ? _dayText(l) : l.otherDay),
                onPressed: _pickDate,
              ),
            ]),
            if (widget.activity == FarmActivity.spray) ...[
              const SizedBox(height: Space.xl),
              Text(l.whichFungicide, style: t.titleMedium),
              RadioGroup<String>(
                groupValue: _product,
                onChanged: (v) => setState(() => _product = v ?? _other),
                child: Column(children: [
                  for (final p in widget.products)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: p.id,
                      title: Text(productShortLabel(p)),
                      subtitle: Text(l.fracGroup(p.frac.join(' + '))),
                    ),
                  RadioListTile<String>(
                    contentPadding: EdgeInsets.zero,
                    value: _other,
                    title: Text(l.otherFungicide),
                  ),
                ]),
              ),
            ],
            const SizedBox(height: Space.xl),
            SizedBox(
              height: 56,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: Text('${l.save}  ·  ${_dayText(l)}', style: const TextStyle(fontSize: 16)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
