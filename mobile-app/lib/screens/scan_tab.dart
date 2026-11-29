import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app/locale_controller.dart';
import '../field/my_field.dart';
import '../l10n/app_localizations.dart';
import '../l10n/labels.dart';
import '../logs/farm_log.dart';
import '../rules/rust_rules.dart';
import '../scan/scan_record.dart';
import '../scan/scan_service.dart';
import '../scan/scan_store.dart';
import '../ui/fasal_theme.dart';
import '../ui/fasal_widgets.dart';
import '../ui/listen_button.dart';
import '../ui/illustrations.dart';
import 'farmer/crop_stage_screen.dart';
import 'farmer/my_field_screen.dart';
import 'farmer/photo_guide_screen.dart';
import 'farmer/processing_screen.dart';
import 'log_activity_sheet.dart';
import 'scan_result_screen.dart';

/// Farmer home (UX audit 2.1–2.5): greeting, what to do today, the one big
/// scan action, and past scans with their verdicts.
class ScanTab extends StatefulWidget {
  /// Null while the models and history are still loading.
  final ValueListenable<ScanService?> service;
  final ValueListenable<String?> loadError;
  final LocaleController? locale;

  /// "My field"; null hides the field row.
  final MyFieldController? field;

  /// Opens the Advisor tab.
  final VoidCallback? onAsk;

  /// Opens the Advisor and asks about this scan (with the app's advice).
  final void Function(ScanRecord record, RustAdvice? advice)? onAskAbout;
  final DateTime Function() now;

  const ScanTab({
    super.key,
    required this.service,
    required this.loadError,
    this.locale,
    this.field,
    this.onAsk,
    this.onAskAbout,
    this.now = DateTime.now,
  });

  @override
  State<ScanTab> createState() => ScanTabState();
}

class ScanTabState extends State<ScanTab> {
  static const _guideKey = 'photo_guide_seen';
  static const _guideTimes = 3;

  final _picker = ImagePicker();
  List<ScanRecord> _history = [];
  FarmLog? _lastSpray;
  bool _sprayPromptDismissed = false;

  ScanStore? get _store => widget.service.value?.store;
  RustRules? get _rules => widget.service.value?.rules;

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

  /// Reloads history and the diary (called when the tab is shown again).
  Future<void> refresh() async {
    final store = _store;
    if (store == null) return;
    final list = await store.list();
    final spray = await store.logs.lastSpray(now: widget.now());
    if (mounted) {
      setState(() {
        _history = list;
        _lastSpray = spray;
      });
    }
  }

  /// The photo guide shows before the first few photos, then only on request.
  Future<bool> _guideIfNew() async {
    var seen = _guideTimes;
    try {
      seen = (await SharedPreferences.getInstance()).getInt(_guideKey) ?? 0;
    } catch (_) {}
    if (seen >= _guideTimes || !mounted) return true;
    final go = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const PhotoGuideScreen()));
    try {
      await (await SharedPreferences.getInstance()).setInt(_guideKey, seen + 1);
    } catch (_) {}
    return go == true;
  }

  Future<void> _scan(ImageSource source) async {
    final service = widget.service.value;
    if (service == null) return;
    if (source == ImageSource.camera && !await _guideIfNew()) return;
    final picked = await _picker.pickImage(source: source, maxWidth: 4000, maxHeight: 4000, imageQuality: 92);
    if (picked == null || !mounted) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;

    final record = await Navigator.of(context).push<ScanRecord>(
      MaterialPageRoute(builder: (_) => ProcessingScreen(photo: bytes, service: service)),
    );
    if (record == null || !mounted) return;
    if (record.kind == ScanKind.retake) {
      final again = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => RetakeScreen(photo: bytes, notALeaf: record.classId == 'other__not_a_leaf'),
      ));
      if (again == true && mounted) await _scan(source);
      return;
    }
    await refresh();
    if (mounted) await _open(record);
  }

  Future<void> _open(ScanRecord r) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ScanResultScreen(
        record: r,
        rules: _rules,
        field: widget.field?.value,
        logs: _store?.logs,
        now: widget.now,
        onAsk: widget.onAsk == null && widget.onAskAbout == null
            ? null
            : () {
                Navigator.of(context).popUntil((route) => route.isFirst);
                if (widget.onAskAbout != null) {
                  widget.onAskAbout!(r, _adviceFor(r));
                } else {
                  widget.onAsk!();
                }
              },
        onRetake: () {
          Navigator.of(context).pop();
          _scan(ImageSource.camera);
        },
        onDelete: () async {
          await _store?.delete(r.id);
        },
        onContextChanged: (stage, variety) async {
          await _store?.updateContext(r.id, cropStage: stage, variety: variety);
        },
      ),
    ));
    await refresh();
  }

  Future<void> _editField() async {
    final c = widget.field;
    if (c == null) return;
    final saved = await Navigator.of(context).push<MyField>(MaterialPageRoute(
      builder: (_) => MyFieldScreen(initial: c.value, rules: _rules, now: widget.now),
    ));
    if (saved != null) await c.save(saved);
  }

  Future<void> _logSpray() async {
    final store = _store;
    final rules = _rules;
    if (store == null) return;
    final saved = await showLogActivitySheet(
      context,
      activity: FarmActivity.spray,
      store: store.logs,
      products: rules?.products ?? const [],
      now: widget.now,
    );
    if (saved != null) await refresh();
  }

  /// The verdict a saved rust scan would get today (no weather: that needs the network).
  RustAdvice? _adviceFor(ScanRecord r) {
    final rules = _rules;
    if (rules == null || r.kind != ScanKind.rust) return null;
    return rules.advise(RustContext(
      severity: r.rustPercent ?? 0,
      stage: cropStageFromKey(r.cropStage),
      variety: rules.resistanceFor(r.variety),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    return ValueListenableBuilder<ScanService?>(
      valueListenable: widget.service,
      builder: (context, service, _) {
        final ready = service != null;
        return CustomScrollView(slivers: [
          SliverSafeArea(
            bottom: false,
            sliver: SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              sliver: SliverToBoxAdapter(
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(l.greeting, style: t.bodyLarge!.copyWith(color: Fasal.onSurfaceVariant)),
                      Text(l.appTitle, style: t.headlineLarge),
                    ]),
                  ),
                  IconButton(
                    tooltip: l.photoTips,
                    onPressed: () => Navigator.of(context)
                        .push<bool>(MaterialPageRoute(builder: (_) => const PhotoGuideScreen()))
                        .then((go) {
                      if (go == true) _scan(ImageSource.camera);
                    }),
                    icon: const Icon(Symbols.help_rounded),
                  ),
                  if (widget.locale != null)
                    TextButton.icon(
                      onPressed: widget.locale!.toggle,
                      icon: const Icon(Symbols.translate_rounded),
                      label: Text(l.switchLanguage),
                    ),
                ]),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, Space.l, 16, Space.xxl),
            sliver: SliverList.list(children: [
              ValueListenableBuilder<String?>(
                valueListenable: widget.loadError,
                builder: (_, err, _) => err == null
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: IconLine(icon: Symbols.error_rounded, color: Fasal.error, text: l.modelsFailedFriendly),
                      ),
              ),
              _TodayCard(
                history: _history,
                lastSpray: _lastSpray,
                now: widget.now(),
                adviceFor: _adviceFor,
                showSprayPrompt: !_sprayPromptDismissed,
                onSprayed: _logSpray,
                onNotYet: () => setState(() => _sprayPromptDismissed = true),
              ),
              const SizedBox(height: Space.xxl),
              Center(
                child: CookieAction(
                  icon: Symbols.photo_camera_rounded,
                  label: l.takePhoto,
                  onPressed: ready ? () => _scan(ImageSource.camera) : null,
                ),
              ),
              if (!ready && widget.loadError.value == null)
                const Padding(padding: EdgeInsets.only(top: 8), child: Center(child: LoadingCookie(size: 28))),
              const SizedBox(height: Space.m),
              Center(
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(minimumSize: const Size(48, 52), textStyle: t.titleMedium),
                  onPressed: ready ? () => _scan(ImageSource.gallery) : null,
                  icon: const Icon(Symbols.photo_library_rounded, size: 22),
                  label: Text(l.fromGallery),
                ),
              ),
              if (widget.onAsk != null) ...[
                const SizedBox(height: Space.xxl),
                // The agent, one tap from home: the app is an advisor, not only a scanner.
                SegmentedGroup(outer: 24, color: Fasal.secondaryContainer, children: [
                  SegmentRow(
                    icon: Symbols.mic_rounded,
                    iconFilled: true,
                    title: l.askAdvisorRow,
                    overline: l.speakQuestion,
                    trailing: const ForwardChevron(),
                    onTap: widget.onAsk,
                  ),
                ]),
              ],
              if (widget.field != null) ...[
                const SizedBox(height: Space.m),
                ValueListenableBuilder<MyField?>(
                  valueListenable: widget.field!,
                  builder: (context, f, _) => _FieldRow(field: f, now: widget.now(), onTap: _editField),
                ),
              ],
              const SizedBox(height: Space.xxl),
              SectionTitle(icon: Symbols.history_rounded, text: l.pastScans),
              if (_history.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                  child: Text(l.firstScanHint, style: t.bodyLarge!.copyWith(color: Fasal.onSurfaceVariant)),
                )
              else
                SegmentedGroup(outer: 24, children: [
                  for (final r in _history.take(20))
                    _HistoryRow(record: r, advice: _adviceFor(r), now: widget.now(), onTap: () => _open(r)),
                ]),
            ]),
          ),
        ]);
      },
    );
  }
}

/// "Today": when to look at the field again, and whether a spray is still
/// protecting the crop (UX audit 2.1, 9.1). Hidden until there is something to say.
class _TodayCard extends StatelessWidget {
  final List<ScanRecord> history;
  final FarmLog? lastSpray;
  final DateTime now;
  final RustAdvice? Function(ScanRecord) adviceFor;
  final bool showSprayPrompt;
  final VoidCallback onSprayed;
  final VoidCallback onNotYet;

  const _TodayCard({
    required this.history,
    required this.lastSpray,
    required this.now,
    required this.adviceFor,
    required this.showSprayPrompt,
    required this.onSprayed,
    required this.onNotYet,
  });

  /// Matches the rules' "recent spray" window (rust_rules.json: recent_spray).
  static const _protectionDays = 14;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final today = DateUtils.dateOnly(now);
    final lastRust = history.where((r) => r.kind == ScanKind.rust).firstOrNull;
    final advice = lastRust == null ? null : adviceFor(lastRust);

    final items = <Widget>[];
    final spoken = <String>[];
    if (lastRust != null && advice?.rule.rescoutDays != null) {
      final since = today.difference(DateUtils.dateOnly(lastRust.createdAt)).inDays;
      final left = advice!.rule.rescoutDays! - since;
      spoken.add(left <= 0 ? '${l.todayCheckField}. ${l.todayCheckFieldWhy(since)}' : l.todayCheckInDays(left));
      items.add(left <= 0
          ? _item(context, Symbols.visibility_rounded, Fasal.tertiary, l.todayCheckField, l.todayCheckFieldWhy(since))
          : _item(context, Symbols.event_upcoming_rounded, Fasal.tertiary, l.todayCheckInDays(left), null));
    }
    final spray = lastSpray;
    if (spray != null) {
      final days = spray.daysBefore(now);
      if (days < _protectionDays) {
        spoken.add('${l.todaySprayProtecting}. ${l.todaySprayDaysLeft(_protectionDays - days)}');
        items.add(_item(context, Symbols.verified_user_rounded, Fasal.primary, l.todaySprayProtecting,
            l.todaySprayDaysLeft(_protectionDays - days),
            filled: true));
      } else if (days < _protectionDays + 7) {
        items.add(_item(context, Symbols.gpp_maybe_rounded, Fasal.tertiary, l.todaySprayWornOff, null));
      }
    }
    final sprayAdvised = advice?.decision == SprayDecision.spray &&
        (spray == null || spray.at.isBefore(lastRust!.createdAt));
    if (sprayAdvised && showSprayPrompt) {
      items.add(Padding(
        padding: const EdgeInsets.only(top: Space.xl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Symbols.sprinkler_rounded, size: 30, color: Fasal.error),
            const SizedBox(width: Space.m + 2),
            Expanded(child: Text(l.todayDidYouSpray, style: t.titleMedium!.copyWith(color: Fasal.onTertiaryContainer))),
          ]),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 44, top: Space.m),
            child: Row(children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48), textStyle: t.titleMedium),
                onPressed: onSprayed,
                icon: const Icon(Symbols.check_rounded, size: 22),
                label: Text(l.yesSprayed),
              ),
              const SizedBox(width: Space.m),
              TextButton(onPressed: onNotYet, child: Text(l.notYet)),
            ]),
          ),
        ]),
      ));
    }
    if (items.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.fromLTRB(Space.xl, Space.l, Space.xl, Space.xl),
      decoration: BoxDecoration(color: Fasal.tertiaryContainer, borderRadius: BorderRadius.circular(32)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Symbols.today_rounded, fill: 1, color: Fasal.tertiary),
          const SizedBox(width: Space.s + 2),
          Expanded(child: Text(l.todayTitle, style: t.titleLarge!.copyWith(color: Fasal.onTertiaryContainer))),
          if (spoken.isNotEmpty)
            ListenButton(text: spoken.join('. '), background: Fasal.tertiary, foreground: Colors.white, size: 44),
        ]),
        ...items,
      ]),
    );
  }

  Widget _item(BuildContext context, IconData icon, Color color, String title, String? sub, {bool filled = false}) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: Space.l + 4),
      child: Row(children: [
        Icon(icon, size: 30, color: color, fill: filled ? 1 : 0),
        const SizedBox(width: Space.m + 2),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: t.titleMedium!.copyWith(color: Fasal.onTertiaryContainer)),
            if (sub != null) const SizedBox(height: 2),
            if (sub != null) Text(sub, style: t.bodyMedium!.copyWith(color: const Color(0xFF5C4A1A))),
          ]),
        ),
      ]),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  final ScanRecord record;
  final RustAdvice? advice;
  final DateTime now;
  final VoidCallback onTap;
  const _HistoryRow({required this.record, required this.advice, required this.now, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final r = record;
    final days = DateUtils.dateOnly(now).difference(DateUtils.dateOnly(r.createdAt)).inDays;
    final chip = switch (advice?.decision) {
      SprayDecision.spray => StatusChip(
          icon: Symbols.sprinkler_rounded,
          label: l.verdictChipSpray,
          background: Fasal.errorContainer,
          foreground: Fasal.onErrorContainer,
          iconColor: Fasal.error),
      SprayDecision.monitor => StatusChip(
          icon: Symbols.visibility_rounded,
          label: l.verdictChipWatch,
          background: Fasal.tertiaryContainer,
          foreground: Fasal.onTertiaryContainer,
          iconColor: Fasal.tertiary),
      SprayDecision.noSpray => StatusChip(
          icon: Symbols.check_circle_rounded,
          label: l.verdictChipOk,
          background: Fasal.primaryContainer,
          foreground: Fasal.onPrimaryContainer,
          iconColor: Fasal.primary),
      null => null,
    };
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(Space.m),
        child: Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Image.file(
              File(r.photoPath),
              width: 56,
              height: 56,
              fit: BoxFit.cover,
              cacheWidth: 168,
              errorBuilder: (_, _, _) => Container(
                width: 56,
                height: 56,
                color: Fasal.surfaceContainerHigh,
                child: const Icon(Symbols.eco_rounded),
              ),
            ),
          ),
          const SizedBox(width: Space.l),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(scanHeadline(context, r), style: t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text(l.daysAgoLabel(days), style: t.bodyMedium!.copyWith(color: Fasal.onSurfaceVariant)),
            ]),
          ),
          ?chip,
        ]),
      ),
    );
  }
}

/// "My field" on home: the crop's stage today from the sowing date, or an
/// invitation to add one (UX audit 1.4).
class _FieldRow extends StatelessWidget {
  final MyField? field;
  final DateTime now;
  final VoidCallback onTap;
  const _FieldRow({required this.field, required this.now, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final f = field;
    final stage = f?.stageOn(now);
    final Widget leading;
    final String overline, title;
    Widget trailing = const ForwardChevron();
    if (f != null && stage != null) {
      leading = StageIllustration(stage, width: 56);
      overline = '${l.myFieldTitle} · ${l.fieldDay(f.daysSinceSowing(now)!)}';
      title = shortStageName(l, stage);
    } else {
      leading = const SizedBox(
        width: 56,
        child: Icon(Symbols.agriculture_rounded, size: 36, fill: 1, color: Fasal.primary),
      );
      overline = l.myFieldTitle;
      title = f?.seasonOver(now) == true ? l.newSeasonSowing : l.addSowingDate;
      trailing = StatusChip(
        icon: Symbols.add_rounded,
        label: l.tellUs,
        background: Fasal.tertiaryContainer,
        foreground: Fasal.onTertiaryContainer,
      );
    }
    return SegmentedGroup(outer: 24, children: [
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(Space.l, Space.l, Space.m, Space.l),
          child: Row(children: [
            leading,
            const SizedBox(width: Space.l),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(overline, style: t.bodyMedium!.copyWith(color: Fasal.onSurfaceVariant)),
                const SizedBox(height: 2),
                Text(title, style: t.titleMedium),
                if (stage == null) const SizedBox(height: Space.xs),
                if (stage == null)
                  Text(l.addSowingDateWhy, style: t.bodyMedium!.copyWith(color: Fasal.onSurfaceVariant)),
              ]),
            ),
            const SizedBox(width: 8),
            trailing,
          ]),
        ),
      ),
    ]);
  }
}
