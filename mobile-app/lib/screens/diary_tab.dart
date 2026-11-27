import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../l10n/labels.dart';
import '../logs/farm_log.dart';
import '../scan/scan_service.dart';
import 'log_activity_sheet.dart';

/// Farm diary: one tap to log a spray, irrigation or fertiliser, and the list
/// of what was logged. The spray rules read the last spray from here.
class DiaryTab extends StatefulWidget {
  final ValueListenable<ScanService?> service;
  final DateTime Function() now;

  const DiaryTab({super.key, required this.service, this.now = DateTime.now});

  @override
  State<DiaryTab> createState() => DiaryTabState();
}

class DiaryTabState extends State<DiaryTab> {
  List<FarmLog> _logs = [];

  FarmLogStore? get _store => widget.service.value?.store.logs;

  @override
  void initState() {
    super.initState();
    widget.service.addListener(refresh);
    refresh();
  }

  @override
  void dispose() {
    widget.service.removeListener(refresh);
    super.dispose();
  }

  /// Also called by the home screen when the tab is shown, since the result
  /// screen can add sprays too.
  Future<void> refresh() async {
    final store = _store;
    if (store == null) return;
    final logs = await store.list();
    if (mounted) setState(() => _logs = logs);
  }

  Future<void> _log(FarmActivity a) async {
    final store = _store;
    if (store == null) return;
    final saved = await showLogActivitySheet(
      context,
      activity: a,
      store: store,
      products: widget.service.value?.rules?.products ?? const [],
      now: widget.now,
    );
    if (saved == null || !mounted) return;
    await refresh();
    if (!mounted) return;
    final l = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(l.savedActivity(l.activity(a))),
        action: SnackBarAction(
          label: l.undo,
          onPressed: () async {
            await store.delete(saved.id!);
            await refresh();
          },
        ),
      ),
    );
  }

  Future<void> _delete(FarmLog entry) async {
    final l = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(l.deleteEntryTitle),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(l.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(l.delete),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _store?.delete(entry.id!);
    await refresh();
  }

  String _product(String? id) {
    if (id == null) return '';
    final p = widget.service.value?.rules?.products
        .where((p) => p.id == id)
        .firstOrNull;
    return p == null ? id : productLabel(p);
  }

  String _when(AppLocalizations l, FarmLog entry) {
    final days = entry.daysBefore(widget.now());
    return days <= 1
        ? l.daysAgoLabel(days)
        : '${formatDate(context, entry.at)}  ·  ${l.daysAgo(days)}';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ScanService?>(
      valueListenable: widget.service,
      builder: (context, service, _) {
        final l = AppLocalizations.of(context);
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              sliver: SliverList.list(
                children: [
                  Text(
                    l.whatDidYouDo,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  for (final a in FarmActivity.values) ...[
                    SizedBox(
                      height: 64,
                      child: FilledButton.tonalIcon(
                        onPressed: service == null ? null : () => _log(a),
                        icon: Icon(activityIcon(a), size: 28),
                        label: Text(
                          l.logButton(a),
                          style: const TextStyle(fontSize: 18),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 8),
                  Text(
                    l.diaryTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ],
              ),
            ),
            if (_logs.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(l.diaryEmpty),
                ),
              )
            else
              SliverList.builder(
                itemCount: _logs.length,
                itemBuilder: (_, i) {
                  final entry = _logs[i];
                  final product = _product(entry.productId);
                  final name = l.activity(entry.activity);
                  return ListTile(
                    leading: Icon(activityIcon(entry.activity)),
                    title: Text(product.isEmpty ? name : '$name: $product'),
                    subtitle: Text(_when(l, entry)),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: l.delete,
                      onPressed: () => _delete(entry),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}
