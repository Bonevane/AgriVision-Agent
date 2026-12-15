import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../l10n/app_localizations.dart';
import '../l10n/labels.dart';
import '../logs/farm_log.dart';
import '../scan/scan_service.dart';
import '../ui/fasal_theme.dart';
import '../ui/fasal_widgets.dart';
import 'log_activity_sheet.dart';

/// Farm diary (UX audit 9.1–9.5): how long the last spray still protects the
/// crop, one tap to log a spray / irrigation / fertiliser, and the entries by
/// week. The spray rules read the last spray from here.
class DiaryTab extends StatefulWidget {
  final ValueListenable<ScanService?> service;
  final DateTime Function() now;

  const DiaryTab({super.key, required this.service, this.now = DateTime.now});

  /// Matches the rules' "recent spray" window (rust_rules.json: recent_spray).
  static const protectionDays = 14;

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
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(l.savedActivity(l.activity(a))),
      action: SnackBarAction(
        label: l.undo,
        onPressed: () async {
          await store.delete(saved.id!);
          await refresh();
        },
      ),
    ));
  }

  /// Tap an entry to change its day or medicine (Zain's test, 15 Dec 2026, D-15).
  Future<void> _edit(FarmLog entry) async {
    final store = _store;
    if (store == null) return;
    final saved = await showLogActivitySheet(
      context,
      activity: entry.activity,
      store: store,
      products: widget.service.value?.rules?.products ?? const [],
      editing: entry,
      now: widget.now,
    );
    if (saved == null || !mounted) return;
    await refresh();
    if (!mounted) return;
    final l = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(l.savedActivity(l.activity(entry.activity))),
      action: SnackBarAction(
        label: l.undo,
        onPressed: () async {
          await store.update(entry);
          await refresh();
        },
      ),
    ));
  }

  /// Delete straight away with Undo, rather than an "are you sure?" (audit principle 7).
  Future<void> _delete(FarmLog entry) async {
    final store = _store;
    if (store == null) return;
    await store.delete(entry.id!);
    await refresh();
    if (!mounted) return;
    final l = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(l.entryDeleted),
      action: SnackBarAction(
        label: l.undo,
        onPressed: () async {
          await store.add(FarmLog(
            at: entry.at,
            activity: entry.activity,
            productId: entry.productId,
            note: entry.note,
            scanId: entry.scanId,
          ));
          await refresh();
        },
      ),
    ));
  }

  String _product(String? id) {
    if (id == null) return '';
    final p = widget.service.value?.rules?.product(id);
    return p == null ? id : productShortLabel(p);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final now = widget.now();
    final today = DateUtils.dateOnly(now);
    final lastSpray = _logs.where((e) => e.activity == FarmActivity.spray && !e.at.isAfter(now)).firstOrNull;
    final thisWeek = _logs.where((e) => today.difference(DateUtils.dateOnly(e.at)).inDays < 7).toList();
    final earlier = _logs.where((e) => today.difference(DateUtils.dateOnly(e.at)).inDays >= 7).toList();

    return ValueListenableBuilder<ScanService?>(
      valueListenable: widget.service,
      builder: (context, service, _) => ListView(
        padding: const EdgeInsets.fromLTRB(16, Space.l, 16, Space.xxl),
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, bottom: Space.xl),
            child: Text(l.diaryTitle, style: t.headlineLarge),
          ),
          if (lastSpray != null) ...[
            _ProtectionBand(spray: lastSpray, now: now, product: _product(lastSpray.productId)),
            const SizedBox(height: Space.xxl),
          ],
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, bottom: Space.m),
            child: Text(l.whatDidYouDo, style: t.titleLarge),
          ),
          // M3 Expressive connected button group: big outer corners, tight inner ones.
          Row(children: [
            for (final (i, a, bg, fg, ic) in [
              (0, FarmActivity.spray, Fasal.errorContainer, Fasal.onErrorContainer, Fasal.error),
              (1, FarmActivity.irrigate, Fasal.waterContainer, Fasal.onWaterContainer, Fasal.water),
              (2, FarmActivity.fertilise, Fasal.tertiaryContainer, Fasal.onTertiaryContainer, Fasal.tertiary),
            ]) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                child: Material(
                  color: bg,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadiusDirectional.horizontal(
                      start: Radius.circular(i == 0 ? 32 : 10),
                      end: Radius.circular(i == 2 ? 32 : 10),
                    ).resolve(Directionality.of(context)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: service == null ? null : () => _log(a),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 108),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(activityIcon(a), size: 36, color: ic),
                        Text(l.activity(a),
                            textAlign: TextAlign.center, style: t.titleMedium!.copyWith(color: fg)),
                      ]),
                    ),
                  ),
                ),
              ),
            ],
          ]),
          const SizedBox(height: Space.xxl),
          if (_logs.isEmpty)
            IconLine(icon: Symbols.edit_note_rounded, color: Fasal.onSurfaceVariant, text: l.diaryEmpty)
          else ...[
            if (thisWeek.isNotEmpty) ...[
              _GroupTitle(l.thisWeek),
              _Entries(entries: thisWeek, product: _product, now: now, onDelete: _delete, onEdit: _edit),
              const SizedBox(height: Space.xl),
            ],
            if (earlier.isNotEmpty) ...[
              _GroupTitle(l.earlier),
              _Entries(entries: earlier, product: _product, now: now, onDelete: _delete, onEdit: _edit),
            ],
          ],
        ],
      ),
    );
  }
}

class _GroupTitle extends StatelessWidget {
  final String text;
  const _GroupTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsetsDirectional.only(start: 4, bottom: Space.s),
        child: Text(text, style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: Fasal.onSurfaceVariant)),
      );
}

class _Entries extends StatelessWidget {
  final List<FarmLog> entries;
  final String Function(String?) product;
  final DateTime now;
  final void Function(FarmLog) onDelete;
  final void Function(FarmLog) onEdit;
  const _Entries({required this.entries, required this.product, required this.now, required this.onDelete, required this.onEdit});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return SegmentedGroup(outer: 24, children: [
      for (final e in entries)
        SegmentRow(
          icon: activityIcon(e.activity),
          iconFilled: true,
          iconColor: switch (e.activity) {
            FarmActivity.spray => Fasal.error,
            FarmActivity.irrigate => Fasal.water,
            FarmActivity.fertilise => Fasal.tertiary,
          },
          title: [l.activity(e.activity), if (product(e.productId).isNotEmpty) product(e.productId)].join(': '),
          overline: _when(context, l, e),
          onTap: () => onEdit(e),
          trailing: IconButton(
            tooltip: l.delete,
            onPressed: () => onDelete(e),
            icon: const Icon(Symbols.delete_rounded),
          ),
        ),
    ]);
  }

  String _when(BuildContext context, AppLocalizations l, FarmLog e) {
    final days = e.daysBefore(now);
    return days <= 1 ? l.daysAgoLabel(days) : '${formatDate(context, e.at)} · ${l.daysAgo(days)}';
  }
}

/// How long the last spray still protects the crop: a 14-day bar, filled for
/// the days gone (UX audit 9.4).
class _ProtectionBand extends StatelessWidget {
  final FarmLog spray;
  final DateTime now;
  final String product;
  const _ProtectionBand({required this.spray, required this.now, required this.product});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    const total = DiaryTab.protectionDays;
    final gone = spray.daysBefore(now).clamp(0, total);
    final left = total - gone;
    final protecting = left > 0;
    final checkDate = DateUtils.dateOnly(spray.at).add(const Duration(days: total));
    return Container(
      padding: const EdgeInsets.all(Space.l + 4),
      decoration: BoxDecoration(
        color: protecting ? Fasal.primaryContainer : Fasal.tertiaryContainer,
        borderRadius: BorderRadius.circular(32),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(protecting ? Symbols.verified_user_rounded : Symbols.gpp_maybe_rounded,
              size: 32, fill: 1, color: protecting ? Fasal.primary : Fasal.tertiary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(protecting ? l.protectionDaysLeft(left) : l.todaySprayWornOff,
                style: t.titleLarge!.copyWith(color: protecting ? Fasal.onPrimaryContainer : Fasal.onTertiaryContainer)),
          ),
        ]),
        const SizedBox(height: Space.l),
        Semantics(
          label: l.protectionDaysLeft(left),
          excludeSemantics: true,
          child: Row(children: [
            for (var d = 0; d < total; d++) ...[
              if (d > 0) const SizedBox(width: 3),
              Expanded(
                child: Container(
                  height: 10,
                  decoration: BoxDecoration(
                    color: d < gone
                        ? (protecting ? Fasal.primary : Fasal.tertiary)
                        : (protecting ? const Color(0xFF8FD18E) : const Color(0xFFE8C677)),
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
            ],
          ]),
        ),
        const SizedBox(height: Space.m),
        Wrap(alignment: WrapAlignment.spaceBetween, runSpacing: 2, spacing: 12, children: [
          Text(
            [l.sprayedOnDay(l.daysAgoInline(spray.daysBefore(now))), if (product.isNotEmpty) product].join(' · '),
            style: t.bodyMedium,
          ),
          Text(l.checkAgainOn(formatDate(context, checkDate)), style: t.bodyMedium),
        ]),
      ]),
    );
  }
}
