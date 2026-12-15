import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../agent/weather_service.dart';
import '../app/locale_controller.dart';
import '../field/my_field.dart';
import '../l10n/app_localizations.dart';
import '../l10n/labels.dart';
import '../logs/farm_log.dart';
import '../rules/rust_rules.dart';
import '../rules/rust_weather.dart';
import '../rules/weather_cache.dart';
import '../scan/scan_record.dart';
import '../ui/fasal_theme.dart';
import '../ui/fasal_widgets.dart';
import '../ui/illustrations.dart';
import '../ui/listen_button.dart';
import 'farmer/crop_stage_screen.dart';
import 'farmer/dealer_screen.dart';
import 'log_activity_sheet.dart';

/// Everything under the photo on a stripe rust result, verdict first
/// (UX audit 5.1–6.7): verdict, how much rust, the crop, which medicine,
/// notes, actions, trust, and details for experts.
class RustAdviceCard extends StatefulWidget {
  final ScanRecord record;
  final RustRules rules;
  final void Function(String cropStage, String variety)? onContextChanged;

  /// Farm diary: the last spray feeds the rules, and "I sprayed" logs one.
  final FarmLogStore? logs;

  /// "My field": acres for the dealer, and the sowing date behind the stage.
  final MyField? field;

  /// Opens the Advisor about this scan; null hides the button.
  final VoidCallback? onAsk;

  /// Swappable for tests; defaults to Open-Meteo.
  final Future<HourlyWeather?> Function(double lat, double lon) fetchWeather;

  /// The phone's location now, for a recent scan saved without one; [ask]
  /// true when the farmer tapped "Allow location". Defaults to the GPS.
  final Future<({double lat, double lon})?> Function({required bool ask})? locate;
  final DateTime Function() now;

  const RustAdviceCard({
    super.key,
    required this.record,
    required this.rules,
    this.onContextChanged,
    this.logs,
    this.field,
    this.onAsk,
    this.fetchWeather = _savedOrLive,
    this.locate,
    this.now = DateTime.now,
  });

  @override
  State<RustAdviceCard> createState() => _RustAdviceCardState();
}

class _RustAdviceCardState extends State<RustAdviceCard> {
  late String _stage = widget.record.cropStage;
  late String _variety = widget.record.variety;
  RustWeatherResult _weather = RustWeatherResult.unknown;

  /// Why there is no weather, shown with a fix; null while loading or when it worked.
  _NoWeather? _noWeather;
  FarmLog? _lastSpray;

  @override
  void initState() {
    super.initState();
    _loadWeather();
    _loadLastSpray();
  }

  Future<void> _loadLastSpray() async {
    final spray = await widget.logs?.lastSpray(now: widget.now());
    if (mounted) setState(() => _lastSpray = spray);
  }

  /// The weather of the 3 days before the scan. A scan saved without a
  /// location (permission missing, or no GPS fix in time) uses the phone's
  /// location now, but only while the scan is recent: the weather API gives
  /// the last 3 days from today, not from an old scan's date.
  Future<void> _loadWeather({bool ask = false}) async {
    final r = widget.record;
    var loc = r.hasLocation ? (lat: r.lat!, lon: r.lon!) : null;
    final recent = widget.now().difference(r.createdAt) < const Duration(hours: 12);
    if (loc == null && recent) {
      try {
        final locate = widget.locate ??
            ({required bool ask}) => ask
                ? WeatherService().askForLocation()
                : WeatherService().getDeviceLocation(requestPermission: false);
        loc = await locate(ask: ask);
      } catch (e) {
        debugPrint('Weather: no location ($e)');
      }
    }
    if (!mounted) return;
    if (loc == null) {
      setState(() => _noWeather = recent ? _NoWeather.location : _NoWeather.oldScan);
      return;
    }
    final hours = await widget.fetchWeather(loc.lat, loc.lon);
    if (!mounted) return;
    setState(() {
      _noWeather = hours == null ? _NoWeather.offline : null;
      if (hours != null) _weather = assessRustWeather(hours, widget.rules.weather);
    });
  }

  Future<void> _editCrop() async {
    final picked = await pickCropContext(context, stage: _stage, variety: _variety, rules: widget.rules);
    if (picked == null || !mounted) return;
    setState(() {
      _stage = picked.$1;
      _variety = picked.$2;
    });
    widget.onContextChanged?.call(_stage, _variety);
  }

  String? _fromSowing(CropStage stage) {
    final f = widget.field;
    final at = widget.record.createdAt;
    if (f == null || stage == CropStage.unknown || f.stageOn(at) != stage) return null;
    return AppLocalizations.of(context).stageFromSowing(f.daysSinceSowing(at)!);
  }

  Future<void> _logSpray() async {
    final logs = widget.logs;
    if (logs == null) return;
    final saved = await showLogActivitySheet(
      context,
      activity: FarmActivity.spray,
      store: logs,
      products: widget.rules.products,
      scanId: widget.record.id,
      now: widget.now,
    );
    if (saved != null) await _loadLastSpray();
  }

  void _openDealer(FungicideOption p) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => DealerScreen(product: p, initialAcres: widget.field?.acres ?? 1),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final spray = _lastSpray;
    final stage = cropStageFromKey(_stage);
    final advice = widget.rules.advise(
      RustContext(
        severity: widget.record.rustPercent ?? 0,
        stage: stage,
        variety: widget.rules.resistanceFor(_variety),
        weather: _weather.risk,
        daysSinceSpray: spray?.daysBefore(widget.now()),
        lastSprayFrac: widget.rules.product(spray?.productId)?.frac ?? const {},
      ),
    );

    final whyChips = <(IconData, String)>[
      if (_weather.risk == WeatherRisk.favourable) (Symbols.dew_point_rounded, l.chipDampNights),
      if (_weather.risk == WeatherRisk.unfavourable)
        _weather.hot(widget.rules.weather)
            ? (Symbols.wb_sunny_rounded, l.chipHotDays)
            : (Symbols.partly_cloudy_day_rounded, l.chipDryWeather),
      if (widget.logs != null)
        spray == null
            ? (Symbols.event_busy_rounded, l.chipNoSprayYet)
            : (Symbols.sprinkler_rounded, l.chipSprayedAgo(l.daysAgoInline(spray.daysBefore(widget.now())))),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Verdict(advice: advice, chips: whyChips),
        if (_noWeather != null) ...[
          const SizedBox(height: Space.m),
          _WeatherMissing(
            reason: _noWeather!,
            onFix: _noWeather == _NoWeather.oldScan ? null : () => _loadWeather(ask: _noWeather == _NoWeather.location),
          ),
        ],
        const SizedBox(height: Space.xl),
        _SeverityScale(percent: widget.record.rustPercent ?? 0),
        const SizedBox(height: Space.xl),
        SegmentedGroup(
          children: [
            SegmentRow(
              icon: Symbols.psychiatry_rounded,
              // Say where the stage came from when it is the sowing-date estimate.
              overline: _fromSowing(stage) ?? l.cropStage,
              title: l.stage(stage),
              trailing: const ForwardChevron(),
              onTap: _editCrop,
            ),
            SegmentRow(
              icon: Symbols.grain_rounded,
              overline: l.varietyLabel,
              title: varietyName(context, widget.rules, _variety),
              trailing: _variety == 'unknown'
                  ? StatusChip(
                      icon: Symbols.add_rounded,
                      label: l.tellUs,
                      background: Fasal.tertiaryContainer,
                      foreground: Fasal.onTertiaryContainer,
                    )
                  : const ForwardChevron(),
              onTap: _editCrop,
            ),
          ],
        ),
        if (advice.products.isNotEmpty) ...[
          const SizedBox(height: Space.xl),
          _Medicine(products: advice.products, onDealer: _openDealer),
        ],
        const SizedBox(height: Space.xl),
        // Only what changes what the farmer does; the rest is under "Why, and safety".
        for (final n in advice.notes.where((n) => _actionNotes.contains(n.id)))
          IconLine(icon: _noteIcon(n.id), text: pick(context, n.en, n.ur)),
        if (advice.rule.rescoutDays != null)
          IconLine(icon: Symbols.event_repeat_rounded, text: l.checkAgainInDays(advice.rule.rescoutDays!)),
        const SizedBox(height: Space.xl),
        if (widget.logs != null && advice.decision == SprayDecision.spray) ...[
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(68)),
            onPressed: _logSpray,
            icon: const Icon(Symbols.check_rounded, fill: 1),
            label: Text(l.iSprayedButton),
          ),
          const SizedBox(height: Space.m),
        ],
        if (widget.onAsk != null)
          FilledButton.tonalIcon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            onPressed: widget.onAsk,
            icon: const Icon(Symbols.mic_rounded),
            label: Text(l.askAboutThis),
          ),
        const SizedBox(height: Space.xl),
        _WhyAndSafety(
          record: widget.record,
          advice: advice,
          sources: widget.rules.sources,
          notes: advice.notes.where((n) => !_actionNotes.contains(n.id)).toList(),
        ),
      ],
    );
  }
}

enum _NoWeather { location, offline, oldScan }

/// Says the advice was given without the weather, and why, with the fix.
class _WeatherMissing extends StatelessWidget {
  final _NoWeather reason;
  final VoidCallback? onFix;
  const _WeatherMissing({required this.reason, this.onFix});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final (IconData icon, String text, String? button) = switch (reason) {
      _NoWeather.location => (Symbols.location_off_rounded, l.weatherNoPhoneLocation, l.allowLocation),
      _NoWeather.offline => (Symbols.cloud_off_rounded, l.weatherOffline, l.tryAgain),
      _NoWeather.oldScan => (Symbols.location_off_rounded, l.weatherNoLocation, null),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconLine(icon: icon, color: Fasal.tertiary, text: text),
        if (button != null && onFix != null)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 36),
            child: TextButton.icon(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: onFix,
              icon: Icon(reason == _NoWeather.location ? Symbols.my_location_rounded : Symbols.refresh_rounded),
              label: Text(button),
            ),
          ),
      ],
    );
  }
}

/// Notes that change what the farmer does next; shown on the result itself.
const _actionNotes = {'patches_only', 'second_spray', 'stage_unknown'};

IconData _noteIcon(String id) => switch (id) {
  'patches_only' => Symbols.filter_center_focus_rounded,
  'flag_leaf' => Symbols.eco_rounded,
  'second_spray' => Symbols.event_repeat_rounded,
  'rotate' => Symbols.sync_alt_rounded,
  'stage_unknown' => Symbols.help_rounded,
  'label' => Symbols.masks_rounded,
  _ => Symbols.info_rounded,
};

/// The answer, in the verdict's colour, with the reasons as chips.
class _Verdict extends StatelessWidget {
  final RustAdvice advice;
  final List<(IconData, String)> chips;
  const _Verdict({required this.advice, required this.chips});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final (Color bg, Color fg, IconData icon) = switch (advice.decision) {
      SprayDecision.spray => (Fasal.error, Colors.white, Symbols.sprinkler_rounded),
      SprayDecision.monitor => (Fasal.tertiaryContainer, Fasal.onTertiaryContainer, Symbols.visibility_rounded),
      SprayDecision.noSpray => (Fasal.primaryContainer, Fasal.onPrimaryContainer, Symbols.check_circle_rounded),
    };
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, Space.xl, Space.xl),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(36)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 48, fill: 1, opticalSize: 48, color: fg),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(l.decision(advice.decision), style: t.displaySmall!.copyWith(color: fg)),
                ),
                ListenButton(
                  text: '${l.decision(advice.decision)}. ${pick(context, advice.rule.en, advice.rule.ur)}',
                  background: Colors.white,
                  foreground: bg == Fasal.error ? Fasal.error : fg,
                  size: 52,
                ),
              ],
            ),
            const SizedBox(height: Space.m),
            Text(pick(context, advice.rule.shortEn, advice.rule.shortUr), style: t.titleMedium!.copyWith(color: fg)),
            if (chips.isNotEmpty) ...[
              const SizedBox(height: Space.l),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (i, label) in chips)
                    Container(
                      constraints: const BoxConstraints(minHeight: 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: fg.withValues(alpha: 0.5)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(i, size: 20, color: fg),
                          const SizedBox(width: 6),
                          Text(label, style: t.bodyMedium!.copyWith(color: fg, height: 1.7)),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Five leaves from clean to covered, the farmer's one highlighted, and a
/// plain sentence instead of the Cobb score (UX audit 5.2).
class _SeverityScale extends StatelessWidget {
  final double percent;
  const _SeverityScale({required this.percent});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final step = rustScaleStep(percent);
    final labels = [l.scaleClean, l.scaleLittle, l.scaleMedium, l.scaleMuch, l.scaleSevere];
    final fraction = percent <= 0
        ? null
        : percent < 5
        ? l.fractionTiny
        : percent < 15
        ? l.fractionTenth
        : percent < 28
        ? l.fractionFifth
        : percent < 42
        ? l.fractionThird
        : percent < 65
        ? l.fractionHalf
        : l.fractionMost;
    return Container(
      padding: const EdgeInsets.all(Space.l + 4),
      decoration: BoxDecoration(color: Fasal.surfaceContainer, borderRadius: BorderRadius.circular(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(icon: Symbols.speed_rounded, text: l.howMuchRust),
          Row(
            children: [
              for (var i = 0; i < 5; i++)
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.only(top: Space.s, bottom: Space.xs),
                    decoration: BoxDecoration(
                      color: i == step ? (step >= 2 ? Fasal.errorContainer : Fasal.primaryContainer) : null,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      children: [
                        RustLeaf(i),
                        const SizedBox(height: Space.xs),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              labels[i],
                              maxLines: 1,
                              style: t.bodyMedium!.copyWith(color: i == step ? Fasal.onSurface : Fasal.onSurfaceVariant),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          if (fraction != null) ...[
            const SizedBox(height: Space.l),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: l.rustShareSentence(fraction)),
                  const TextSpan(text: '  '),
                  numSpan(context, '${percent.toStringAsFixed(0)}%'),
                ],
              ),
              style: t.bodyLarge,
            ),
          ],
        ],
      ),
    );
  }
}

/// Which medicine: the brand first, dose per tank and per acre, the dealer button.
class _Medicine extends StatelessWidget {
  final List<FungicideOption> products;
  final void Function(FungicideOption) onDealer;
  const _Medicine({required this.products, required this.onDealer});

  String _amount(AppLocalizations l, FungicideOption p) {
    final n = p.amount == p.amount.roundToDouble() ? p.amount.toInt().toString() : '${p.amount}';
    return p.unit == 'ml' ? l.amountMl(n) : l.amountGrams(n);
  }

  void _showOthers(BuildContext context) {
    final l = AppLocalizations.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(l.otherMedicines, style: Theme.of(c).textTheme.headlineSmall),
            const SizedBox(height: Space.l),
            SegmentedGroup(
              children: [
                for (final p in products)
                  SegmentRow(
                    icon: Symbols.medication_rounded,
                    title: p.brands.isEmpty ? p.active : p.brands.join(' / '),
                    overline: '${_amount(l, p)} · ${l.perAcre}',
                    trailing: const Icon(Symbols.storefront_rounded),
                    onTap: () {
                      Navigator.pop(c);
                      onDealer(p);
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final p = products.first;
    final brand = p.brands.isEmpty ? p.active : p.brands.first;
    final brandUr = p.brandsUr.isEmpty ? '' : p.brandsUr.first;
    return Container(
      padding: const EdgeInsets.all(Space.l + 4),
      decoration: BoxDecoration(color: Fasal.surfaceContainer, borderRadius: BorderRadius.circular(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(icon: Symbols.medication_rounded, text: l.whichMedicine),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              brand,
              textDirection: TextDirection.ltr,
              style: numStyle(context, size: 30, weight: FontWeight.w700, color: Fasal.onSurface),
            ),
          ),
          Text(
            [if (Fasal.isUrdu(context) && brandUr.isNotEmpty) brandUr, l.orSameIngredient].join(' · '),
            style: t.bodyMedium!.copyWith(color: Fasal.onSurfaceVariant),
          ),
          const SizedBox(height: Space.l),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _DoseTile(
                    icon: Symbols.backpack_rounded,
                    label: l.perTank,
                    value: Text(l.perTankPending, style: t.titleMedium!.copyWith(color: Fasal.onTertiaryContainer)),
                    background: Fasal.tertiaryContainer,
                    foreground: Fasal.onTertiaryContainer,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _DoseTile(
                    icon: Symbols.landscape_rounded,
                    label: l.perAcre,
                    value: Text(_amount(l, p), style: t.headlineSmall),
                    background: Fasal.surface,
                    foreground: Fasal.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.s),
          IconLine(
            icon: Symbols.schedule_rounded,
            color: Fasal.tertiary,
            text: p.phiDays != null ? l.phiDays(p.phiDays!) : l.phiReadLabel,
          ),
          const SizedBox(height: Space.m),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                  onPressed: () => onDealer(p),
                  icon: const Icon(Symbols.storefront_rounded),
                  label: Text(l.showDealer),
                ),
              ),
              if (products.length > 1) ...[
                const SizedBox(width: 8),
                IconButton.outlined(
                  tooltip: l.otherMedicines,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(56, 56),
                    side: const BorderSide(color: Fasal.outlineVariant),
                  ),
                  onPressed: () => _showOthers(context),
                  icon: const Icon(Symbols.more_horiz_rounded),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _DoseTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final Widget value;
  final Color background;
  final Color foreground;
  const _DoseTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.background,
    required this.foreground,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.l),
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(22)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 20, color: foreground),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label, style: Theme.of(context).textTheme.bodyMedium!.copyWith(color: foreground)),
            ),
          ],
        ),
        const SizedBox(height: Space.s),
        value,
      ],
    ),
  );
}

/// Collapsed, out of the farmer's way (UX audit 5.2): the full reason, the
/// background and safety notes, the "not yet reviewed" warning, and the
/// numbers an extension officer would want (Cobb score, rule, sources).
class _WhyAndSafety extends StatelessWidget {
  final ScanRecord record;
  final RustAdvice advice;
  final Map<String, String> sources;
  final List<RustNote> notes;
  const _WhyAndSafety({required this.record, required this.advice, required this.sources, required this.notes});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final t = Theme.of(context).textTheme;
    final small = numStyle(context, size: 13.5, weight: FontWeight.w400, color: Fasal.onSurfaceVariant);
    final lines = [
      if (record.cobbLabel != null) 'Cobb ${record.cobbLabel}',
      if (!record.dummyModel) '${(record.confidence * 100).round()}% confidence',
      '${(record.rustPercent ?? 0).toStringAsFixed(1)}% rust patches',
      if (record.hasLocation) '${record.lat!.toStringAsFixed(4)}, ${record.lon!.toStringAsFixed(4)}',
      'Rule: ${advice.rule.id}',
    ];
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: Material(
        color: Fasal.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          tilePadding: const EdgeInsetsDirectional.fromSTEB(Space.l + 4, Space.xs, Space.l, Space.xs),
          leading: const Icon(Symbols.help_rounded, color: Fasal.primary),
          title: Text(l.whyAndSafety, style: t.titleMedium),
          subtitle: advice.reviewed
              ? null
              : Text(l.notReviewedShort, style: t.bodyMedium!.copyWith(color: Fasal.tertiary)),
          childrenPadding: const EdgeInsets.fromLTRB(Space.l + 4, 0, Space.l + 4, Space.l + 4),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(pick(context, advice.rule.en, advice.rule.ur), style: t.bodyLarge),
            const SizedBox(height: Space.m),
            for (final n in notes) IconLine(icon: _noteIcon(n.id), text: pick(context, n.en, n.ur)),
            if (!advice.reviewed)
              IconLine(icon: Symbols.info_rounded, filled: true, color: Fasal.tertiary, text: l.notReviewedWarning),
            const SizedBox(height: Space.l),
            Row(children: [
              const Icon(Symbols.science_rounded, size: 20, color: Fasal.onSurfaceVariant),
              const SizedBox(width: Space.s),
              Text(l.expertDetails, style: t.bodyMedium!.copyWith(color: Fasal.onSurfaceVariant)),
            ]),
            const SizedBox(height: Space.s),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(lines.join(' · '), style: small),
                const SizedBox(height: Space.s),
                for (final id in advice.sourceIds) Text('• ${sources[id] ?? id} [$id]', style: small),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Live weather when online, the phone's saved weather when not.
Future<HourlyWeather?> _savedOrLive(double lat, double lon) => WeatherCache.shared.pastWeather(lat, lon);
