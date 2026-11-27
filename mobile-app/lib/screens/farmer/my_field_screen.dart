import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../app/locale_controller.dart';
import '../../field/my_field.dart';
import '../../l10n/app_localizations.dart';
import '../../l10n/labels.dart';
import '../../rules/rust_rules.dart';
import '../../ui/fasal_theme.dart';
import '../../ui/fasal_widgets.dart';
import '../../ui/illustrations.dart';
import 'crop_stage_screen.dart';
import 'dealer_screen.dart';

/// "My field" (UX audit 1.4): sowing date in two taps (month, then start /
/// middle / end), variety by name, and acres. Shows the crop stage the app
/// will assume. Pops the saved [MyField], or null on back / skip.
class MyFieldScreen extends StatefulWidget {
  final MyField? initial;
  final RustRules? rules;

  /// Onboarding: no back arrow, and a "skip for now" button.
  final bool onboarding;
  final DateTime Function() now;

  /// Called instead of popping, when the screen is not a pushed route.
  final ValueChanged<MyField?>? onDone;

  const MyFieldScreen({
    super.key,
    this.initial,
    this.rules,
    this.onboarding = false,
    this.onDone,
    this.now = DateTime.now,
  });

  @override
  State<MyFieldScreen> createState() => _MyFieldScreenState();
}

class _MyFieldScreenState extends State<MyFieldScreen> {
  late DateTime? _sown = widget.initial?.seasonOver(widget.now()) == true ? null : widget.initial?.sownOn;
  late DateTime? _month = _sown == null ? null : DateTime(_sown!.year, _sown!.month);
  late String _variety = widget.initial?.variety ?? 'unknown';
  late int _acres = widget.initial?.acres ?? 1;

  static const _partDays = [(1, 5), (11, 15), (21, 25)]; // (first day, day used)

  int? get _part => _sown == null ? null : (_sown!.day <= 10 ? 0 : (_sown!.day <= 20 ? 1 : 2));

  void _pickMonth(DateTime m) => setState(() {
    _month = m;
    // Keep the part of the month if one was chosen; otherwise wait for it.
    _sown = _part == null ? null : _dateFor(m, _part!);
  });

  DateTime _dateFor(DateTime month, int part) {
    final d = DateTime(month.year, month.month, _partDays[part].$2);
    final today = DateUtils.dateOnly(widget.now());
    return d.isAfter(today) ? today : d;
  }

  bool _future(DateTime month, [int part = 0]) =>
      DateTime(month.year, month.month, _partDays[part].$1).isAfter(widget.now());

  Future<void> _exactDate() async {
    final now = widget.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _sown ?? now,
      currentDate: now,
      firstDate: now.subtract(const Duration(days: seasonDays)),
      lastDate: now,
      // The calendar's cells have a fixed height: past 1.15x Urdu no longer fits.
      builder: (context, child) => MediaQuery.withClampedTextScaling(maxScaleFactor: 1.15, child: child!),
    );
    if (picked == null) return;
    setState(() {
      _sown = picked;
      _month = DateTime(picked.year, picked.month);
    });
  }

  void _close(MyField? f) => widget.onDone != null ? widget.onDone!(f) : Navigator.pop(context, f);

  void _save() => _close(MyField(sownOn: _sown, variety: _variety, acres: _acres));

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final urdu = Fasal.isUrdu(context);
    final now = widget.now();
    final months = sowingMonths(now);
    final sown = _sown;
    final field = MyField(sownOn: sown, variety: _variety, acres: _acres);
    final stage = field.stageOn(now);

    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: !widget.onboarding),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  Padding(
                    padding: EdgeInsetsDirectional.only(start: 4, bottom: Space.xl, top: widget.onboarding ? Space.xl : Space.s),
                    child: Row(
                      children: [
                        const Icon(Symbols.agriculture_rounded, size: 34, fill: 1, color: Fasal.primary),
                        const SizedBox(width: 10),
                        Expanded(child: Text(l.myFieldTitle, style: t.headlineLarge)),
                      ],
                    ),
                  ),
                  SectionTitle(icon: Symbols.calendar_month_rounded, text: l.whenSown),
                  _Connected(
                    children: [
                      for (final m in months)
                        _Segment(
                          selected: _month == m,
                          onTap: _future(m) ? null : () => _pickMonth(m),
                          // Urdu has no short month names.
                          child: Text(
                            DateFormat(urdu ? 'MMMM' : 'MMM', locale).format(m),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            softWrap: false,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: Space.s),
                  _Connected(
                    children: [
                      for (final (i, label) in [(0, l.sowStart), (1, l.sowMiddle), (2, l.sowEnd)])
                        _Segment(
                          selected: _part == i && sown != null && months.contains(_month),
                          onTap: _month == null || _future(_month!, i)
                              ? null
                              : () => setState(() => _sown = _dateFor(_month!, i)),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(label, textAlign: TextAlign.center, maxLines: 1, softWrap: false),
                              Num(['1–10', '11–20', '21–31'][i], size: 14, weight: FontWeight.w400),
                            ],
                          ),
                        ),
                    ],
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: _exactDate,
                      icon: const Icon(Symbols.edit_calendar_rounded),
                      label: Text(l.exactDate),
                    ),
                  ),
                  if (sown != null && stage != null)
                    _StageCard(stage: stage, sown: sown, days: field.daysSinceSowing(now)!),
                  const SizedBox(height: Space.xxl),
                  SectionTitle(icon: Symbols.grain_rounded, text: l.varietyLabel),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final v in widget.rules?.varieties ?? const <WheatVariety>[])
                        ChoicePill(
                          label: pick(context, v.en, v.ur),
                          selected: _variety == v.id,
                          onTap: () => setState(() => _variety = v.id),
                        ),
                      ChoicePill(
                        label: l.otherVariety,
                        selected: _variety == 'other',
                        onTap: () => setState(() => _variety = 'other'),
                      ),
                      ChoicePill(
                        label: l.dontKnow,
                        selected: _variety == 'unknown',
                        onTap: () => setState(() => _variety = 'unknown'),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.xxl),
                  SectionTitle(icon: Symbols.landscape_rounded, text: l.yourArea),
                  AcreStepper(value: _acres, onChanged: (v) => setState(() => _acres = v)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, Space.m, 16, Space.l),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(64)),
                    onPressed: _save,
                    icon: const Icon(Symbols.check_rounded, fill: 1),
                    label: Text(l.save),
                  ),
                  if (widget.onboarding)
                    TextButton(
                      style: TextButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      onPressed: () => _close(null),
                      child: Text(l.skipForNow),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The stage the app will assume, as a picture and a name.
class _StageCard extends StatelessWidget {
  final CropStage stage;
  final DateTime sown;
  final int days;
  const _StageCard({required this.stage, required this.sown, required this.days});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(Space.l + 4),
      decoration: BoxDecoration(color: Fasal.primaryContainer, borderRadius: BorderRadius.circular(32)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              StageIllustration(stage, width: 76),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.cropNowAbout, style: t.bodyMedium!.copyWith(color: Fasal.onPrimaryContainer)),
                    const SizedBox(height: 2),
                    Text(shortStageName(l, stage), style: t.headlineSmall!.copyWith(color: Fasal.onPrimaryContainer)),
                    const SizedBox(height: Space.xs),
                    Text(
                      '${l.sownOnDate(formatDate(context, sown))} · ${l.daysAgo(days)}',
                      style: t.bodyMedium!.copyWith(color: Fasal.onPrimaryContainer),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.m),
          IconLine(icon: Symbols.info_rounded, color: Fasal.primary, text: l.stageEstimateNote),
        ],
      ),
    );
  }
}

/// A row of equal segments in an M3 Expressive connected button group.
class _Connected extends StatelessWidget {
  final List<_Segment> children;
  const _Connected({required this.children});

  @override
  Widget build(BuildContext context) {
    final dir = Directionality.of(context);
    final n = children.length;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < n; i++) ...[
            if (i > 0) const SizedBox(width: 3),
            Expanded(
              child: children[i]._build(
                context,
                BorderRadiusDirectional.horizontal(
                  start: Radius.circular(i == 0 ? 28 : 10),
                  end: Radius.circular(i == n - 1 ? 28 : 10),
                ).resolve(dir),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Segment {
  final bool selected;
  final VoidCallback? onTap;
  final Widget child;
  const _Segment({required this.selected, required this.onTap, required this.child});

  Widget _build(BuildContext context, BorderRadius radius) {
    final t = Theme.of(context).textTheme;
    final fg = onTap == null ? Fasal.onSurface.withValues(alpha: 0.38) : (selected ? Fasal.onPrimary : Fasal.onSurface);
    return Semantics(
      selected: selected,
      button: true,
      enabled: onTap != null,
      child: Material(
        color: selected ? Fasal.primary : Fasal.surfaceContainer,
        // Selected segments round off fully: an M3 Expressive shape change.
        shape: RoundedRectangleBorder(borderRadius: selected ? BorderRadius.circular(28) : radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: Space.s),
              child: Center(
                child: DefaultTextStyle.merge(
                  style: t.titleMedium!.copyWith(color: fg),
                  child: IconTheme.merge(
                    data: IconThemeData(color: fg),
                    child: FittedBox(fit: BoxFit.scaleDown, child: child),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
