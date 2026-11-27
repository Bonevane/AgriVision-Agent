import 'package:flutter/material.dart';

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
                Text('About your crop', style: t.titleMedium),
                const SizedBox(height: 12),
                DropdownButtonFormField<CropStage>(
                  initialValue: _stage,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Crop stage', border: OutlineInputBorder()),
                  items: [
                    for (final s in CropStage.values) DropdownMenuItem(value: s, child: Text(stageLabel(s))),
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
                  decoration: const InputDecoration(
                      labelText: 'Is your variety resistant to yellow rust?', border: OutlineInputBorder()),
                  items: [
                    for (final v in VarietyResistance.values) DropdownMenuItem(value: v, child: Text(varietyLabel(v))),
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

String stageLabel(CropStage s) => switch (s) {
      CropStage.unknown => "Don't know",
      CropStage.tillering => 'Tillering (plants spreading)',
      CropStage.jointing => 'Stem growing (jointing)',
      CropStage.flagLeaf => 'Flag leaf out / boot',
      CropStage.heading => 'Ear out / flowering',
      CropStage.grainFill => 'Grain filling (milky or doughy)',
      CropStage.ripening => 'Ripening (turning yellow)',
    };

String varietyLabel(VarietyResistance v) => switch (v) {
      VarietyResistance.unknown => "Don't know",
      VarietyResistance.susceptible => 'No, it gets rust easily',
      VarietyResistance.moderate => 'Somewhat resistant',
      VarietyResistance.resistant => 'Yes, resistant',
    };

String decisionLabel(SprayDecision d) => switch (d) {
      SprayDecision.noSpray => 'No spray needed',
      SprayDecision.monitor => 'Keep watching',
      SprayDecision.spray => 'Spray recommended',
    };

class _WeatherLine extends StatelessWidget {
  final bool loading;
  final RustWeatherResult result;
  final bool hasLocation;
  final RustWeatherThresholds thresholds;

  const _WeatherLine({required this.loading, required this.result, required this.hasLocation, required this.thresholds});

  @override
  Widget build(BuildContext context) {
    final String text;
    final IconData icon;
    if (loading) {
      text = 'Checking the last 3 days of weather...';
      icon = Icons.cloud_sync_outlined;
    } else if (result.risk == WeatherRisk.favourable) {
      text = 'Weather: the last 3 days had cool, damp hours that let rust spread (${result.longestRunHours} h in a row).';
      icon = Icons.water_drop;
    } else if (result.risk == WeatherRisk.unfavourable) {
      text = result.hot(thresholds)
          ? 'Weather: hot days recently. Rust slows down in heat.'
          : 'Weather: no rust-spreading conditions in the last 3 days.';
      icon = Icons.wb_sunny_outlined;
    } else {
      text = hasLocation ? 'Weather: not available (offline).' : 'Weather: not available (no location for this scan).';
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
    final s = spray;
    final String text;
    if (s == null) {
      text = 'Last spray: none logged. Log sprays in the Diary tab.';
    } else {
      final days = s.daysBefore(now);
      final when = switch (days) { 0 => 'today', 1 => 'yesterday', _ => '$days days ago' };
      text = 'Last spray: $when${product == null ? '' : ' (${productLabel(product!)})'}.';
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
                child: Text(decisionLabel(advice.decision),
                    style: t.titleLarge?.copyWith(color: fg, fontWeight: FontWeight.w600)),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(advice.rule.en, style: t.bodyLarge),
                if (rescout != null) ...[
                  const SizedBox(height: 8),
                  Text('Check the field again in $rescout days.', style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                ],
                for (final n in advice.notes) ...[
                  const SizedBox(height: 8),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('•  '),
                    Expanded(child: Text(n.en)),
                  ]),
                ],
                if (advice.products.isNotEmpty) ...[
                  const Divider(height: 32),
                  Text('Fungicides used for yellow rust in Pakistan', style: t.titleSmall),
                  const SizedBox(height: 4),
                  Text('Pick one. Buy by the active ingredient on the label, not the brand.', style: t.bodySmall),
                  for (final p in advice.products) _ProductTile(p),
                ],
                if (onSprayed != null) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      onPressed: onSprayed,
                      icon: const Icon(Icons.check),
                      label: const Text('I sprayed'),
                    ),
                  ),
                ],
                if (!advice.reviewed) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      'This advice has not yet been checked by an agronomist. '
                      'Confirm with your local agriculture extension officer before spraying.',
                      style: t.bodySmall,
                    ),
                  ),
                ],
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text('Why? (${advice.sourceIds.length} sources)', style: t.bodyMedium),
                    children: [
                      for (final id in advice.sourceIds)
                        Align(
                          alignment: Alignment.centerLeft,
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
    final brands = p.brands.isEmpty ? '' : ' (${p.brands.join(', ')})';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${p.active}$brands', style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          Text('${p.dose}  ·  FRAC group ${p.frac.join(' + ')}', style: t.bodySmall),
          Text(
            p.phiDays != null
                ? 'Wait ${p.phiDays} days after spraying before harvest.'
                : 'Waiting days before harvest: read the label.',
            style: t.bodySmall,
          ),
          if (p.doseNote != null) Text(p.doseNote!, style: t.bodySmall?.copyWith(fontStyle: FontStyle.italic)),
        ],
      ),
    );
  }
}
