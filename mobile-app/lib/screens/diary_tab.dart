import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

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
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Saved: ${activityLabel(a).toLowerCase()}'),
      action: SnackBarAction(label: 'Undo', onPressed: () async {
        await store.delete(saved.id!);
        await refresh();
      }),
    ));
  }

  Future<void> _delete(FarmLog l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete this entry?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await _store?.delete(l.id!);
    await refresh();
  }

  String _product(String? id) {
    if (id == null) return '';
    final p = widget.service.value?.rules?.products.where((p) => p.id == id).firstOrNull;
    return p == null ? id : productLabel(p);
  }

  String _when(FarmLog l) {
    final days = l.daysBefore(widget.now());
    final date = '${l.at.day}/${l.at.month}/${l.at.year}';
    return switch (days) { 0 => 'Today', 1 => 'Yesterday', _ => '$date  ·  $days days ago' };
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ScanService?>(
      valueListenable: widget.service,
      builder: (context, service, _) => CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            sliver: SliverList.list(children: [
              Text('What did you do today?', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final a in FarmActivity.values) ...[
                SizedBox(
                  height: 64,
                  child: FilledButton.tonalIcon(
                    onPressed: service == null ? null : () => _log(a),
                    icon: Icon(activityIcon(a), size: 28),
                    label: Text('I ${activityLabel(a).toLowerCase()}', style: const TextStyle(fontSize: 18)),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 8),
              Text('Diary', style: Theme.of(context).textTheme.titleMedium),
            ]),
          ),
          if (_logs.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('Nothing logged yet. Logging your sprays helps the app know when you can spray again.'),
              ),
            )
          else
            SliverList.builder(
              itemCount: _logs.length,
              itemBuilder: (_, i) {
                final l = _logs[i];
                final product = _product(l.productId);
                return ListTile(
                  leading: Icon(activityIcon(l.activity)),
                  title: Text(product.isEmpty ? activityLabel(l.activity) : '${activityLabel(l.activity)}: $product'),
                  subtitle: Text(_when(l)),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Delete',
                    onPressed: () => _delete(l),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
