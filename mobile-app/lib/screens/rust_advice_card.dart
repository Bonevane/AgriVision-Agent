import 'package:flutter/material.dart';

import '../app/locale_controller.dart';
import '../l10n/app_localizations.dart';
import '../l10n/labels.dart';
import '../logs/farm_log.dart';
import '../rules/rust_rules.dart';
import '../rules/rust_weather.dart';
import '../scan/scan_record.dart';
import 'log_activity_sheet.dart';

/// "What to do" for a stripe rust scan: the farmer sets crop stage and variety,
/// the rules decide. Weather is fetched if the scan has a location and the
/// phone is online; otherwise the rules run without it.
class RustAdviceCard extends StatefulWidget {
  final ScanRecord record;
  final RustRules rules;
  final void Function(String cropStage, String variety)? onContextChanged;

  /// Farm diary: the last spray feeds the rules, and "I sprayed" logs one.
  final FarmLogStore? logs;

  /// Swappable for tests; defaults to Open-Meteo.
  final Future<HourlyWeather?> Function(double lat, double lon) fetchWeather;
  final DateTime Function() now;

  const RustAdviceCard({
    super.key,
    required this.record,
    required this.rules,
    this.onContextChanged,
    this.logs,
    this.fetchWeather = fetchHourlyWeather,
    this.now = DateTime.now,
  });

  @override
  State<RustAdviceCard> createState() => _RustAdviceCardState();
}

class _RustAdviceCardState extends State<RustAdviceCard> {
  late CropStage _stage = cropStageFromKey(widget.record.cropStage);
  late VarietyResistance _variety = VarietyResistance.values
      .firstWhere((v) => v.name == widget.record.variety, orElse: () => VarietyResistance.unknown);
  RustWeatherResult _weather = RustWeatherResult.unknown;
  bool _weatherLoading = false;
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

  FungicideOption? _product(String? id) => widget.rules.products.where((p) => p.id == id).firstOrNull;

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

  Future<void> _loadWeather() async {
    final r = widget.record;
    if (!r.hasLocation) return;
    setState(() => _weatherLoading = true);
    final hours = await widget.fetchWeather(r.lat!, r.lon!);
    if (!mounted) return;
    setState(() {
      _weatherLoading = false;
      if (hours != null) _weather = assessRustWeather(hours, widget.rules.weather);
    });
  }

  void _changed() => widget.onContextChanged?.call(cropStageKey(_stage), _variety.name);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);
    final spray = _lastSpray;
    final advice = widget.rules.advise(RustContext(
      severity: widget.record.rustPercent ?? 0,
      stage: _stage,
      variety: _variety,
      weather: _weather.risk,
      daysSinceSpray: spray?.daysBefore(widget.now()),
      lastSprayFrac: _product(spray?.productId)?.frac ?? const {},
    ));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.aboutYourCrop, style: t.titleMedium),
                const SizedBox(height: 12),
                DropdownButtonFormField<CropStage>(
                  initialValue: _stage,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: l.cropStage, border: const OutlineInputBorder()),
                  items: [
                    for (final s in CropStage.values) DropdownMenuItem(value: s, child: Text(l.stage(s))),
                  ],
                  onChanged: (s) {
                    if (s == null) return;
                    setState(() => _stage = s);
                    _changed();
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<VarietyResistance>(
                  initialValue: _variety,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: l.varietyQuestion, border: const OutlineInputBorder()),
                  items: [
                    for (final v in VarietyResistance.values) DropdownMenuItem(value: v, child: Text(l.variety(v))),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _variety = v);
                    _changed();
                  },
                ),
                const SizedBox(height: 12),
                if (widget.logs != null) ...[
                  _LastSprayLine(spray: spray, product: _product(spray?.productId), now: widget.now()),
                  const SizedBox(height: 8),
                ],
                _WeatherLine(loading: _weatherLoading, result: _weather, hasLocation: widget.record.hasLocation,
                    thresholds: widget.rules.weather),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        _DecisionCard(
          advice: advice,
          sources: widget.rules.sources,
          onSprayed: widget.logs != null && advice.decision == SprayDecision.spray ? _logSpray : null,
        ),
      ],
    );
  }
}

class _WeatherLine extends StatelessWidget {
  final bool loading;
  final RustWeatherResult result;
  final bool hasLocation;
  final RustWeatherThresholds thresholds;

  const _WeatherLine({required this.loading, required this.result, required this.hasLocation, required this.thresholds});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final String text;
    final IconData icon;
    if (loading) {
      text = l.weatherLoading;
      icon = Icons.cloud_sync_outlined;
    } else if (result.risk == WeatherRisk.favourable) {
      text = l.weatherFavourable(result.longestRunHours);
      icon = Icons.water_drop;
    } else if (result.risk == WeatherRisk.unfavourable) {
      text = result.hot(thresholds) ? l.weatherHot : l.weatherNoRisk;
      icon = Icons.wb_sunny_outlined;
    } else {
      text = hasLocation ? l.weatherOffline : l.weatherNoLocation;
      icon = Icons.cloud_off_outlined;
    }
    return Row(children: [
      Icon(icon, size: 20),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
    ]);
  }
}

class _LastSprayLine extends StatelessWidget {
  final FarmLog? spray;
  final FungicideOption? product;
  final DateTime now;
  const _LastSprayLine({required this.spray, required this.product, required this.now});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final s = spray;
    final String text;
    if (s == null) {
      text = l.lastSprayNone;
    } else {
      final when = l.daysAgoInline(s.daysBefore(now));
      text = product == null ? l.lastSpray(when) : l.lastSprayWithProduct(when, productLabel(product!));
    }
    return Row(children: [
      const Icon(Icons.sanitizer, size: 20),
      const SizedBox(width: 8),
      Expanded(child: Text(text, style: Theme.of(context).textTheme.bodySmall)),
    ]);
  }
}

class _DecisionCard extends StatelessWidget {
  final RustAdvice advice;
  final Map<String, String> sources;
  final VoidCallback? onSprayed;
  const _DecisionCard({required this.advice, required this.sources, this.onSprayed});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context);
    final (Color bg, Color fg, IconData icon) = switch (advice.decision) {
      SprayDecision.noSpray => (Colors.green.shade50, Colors.green.shade900, Icons.check_circle),
      SprayDecision.monitor => (Colors.amber.shade50, Colors.brown.shade800, Icons.visibility),
      SprayDecision.spray => (Colors.red.shade50, Colors.red.shade900, Icons.sanitizer),
    };
    final rescout = advice.rule.rescoutDays;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: bg,
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Icon(icon, color: fg, size: 32),
              const SizedBox(width: 12),
              Expanded(
                child: Text(l.decision(advice.decision),
                    style: t.titleLarge?.copyWith(color: fg, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(pick(context, advice.rule.en, advice.rule.ur), style: t.bodyLarge),
                if (rescout != null) ...[
                  const SizedBox(height: 8),
                  Text(l.checkAgainInDays(rescout), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                ],
                for (final n in advice.notes) ...[
                  const SizedBox(height: 8),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('•  '),
                    Expanded(child: Text(pick(context, n.en, n.ur))),
                  ]),
                ],
                if (advice.products.isNotEmpty) ...[
                  const Divider(height: 32),
                  Text(l.fungicidesTitle, style: t.titleSmall),
                  const SizedBox(height: 4),
                  Text(l.pickOneProduct, style: t.bodySmall),
                  for (final p in advice.products) _ProductTile(p),
                ],
                if (onSprayed != null) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: onSprayed,
                      icon: const Icon(Icons.check),
                      label: Text(l.iSprayedButton),
                    ),
                  ),
                ],
                if (!advice.reviewed) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
                    child: Text(l.notReviewedWarning, style: t.bodySmall),
                  ),
                ],
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(l.whySources(advice.sourceIds.length), style: t.bodyMedium),
                    children: [
                      for (final id in advice.sourceIds)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text('${sources[id] ?? id}  [$id]', style: t.bodySmall),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductTile extends StatelessWidget {
  final FungicideOption p;
  const _ProductTile(this.p);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context);
    final brands = p.brands.isEmpty ? '' : ' (${p.brands.join(', ')})';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${p.active}$brands', style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          Text('${pick(context, p.dose, p.doseUr)}  ·  ${l.fracGroup(p.frac.join(' + '))}', style: t.bodySmall),
          Text(
            p.phiDays != null ? l.phiDays(p.phiDays!) : l.phiReadLabel,
            style: t.bodySmall,
          ),
          if (p.doseNote != null) Text(pick(context, p.doseNote!, p.doseNoteUr ?? ''), style: t.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
        ],
      ),
    );
  }
}
