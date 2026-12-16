import 'dart:convert';

/// Rule-based stripe rust spray advice, read from assets/rules/rust_rules.json.
///
/// The decision is deterministic: the first rule whose conditions all match
/// wins. Gemma may explain the result in words, but it never makes the
/// decision or picks a product.

enum SprayDecision { noSpray, monitor, spray }

SprayDecision _decision(String s) => switch (s) {
      'no_spray' => SprayDecision.noSpray,
      'monitor' => SprayDecision.monitor,
      'spray' => SprayDecision.spray,
      _ => throw FormatException('Unknown decision "$s"'),
    };

/// Growth stage, in the farmer's terms.
enum CropStage {
  unknown,

  /// Tillering: plants spreading, before the stem grows.
  tillering,

  /// Jointing / stem elongation.
  jointing,

  /// Boot and flag leaf out.
  flagLeaf,

  /// Ear out, flowering.
  heading,

  /// After flowering: milk and dough grain.
  grainFill,

  /// Turning yellow, nearly ready to harvest.
  ripening,
}

const _stageKeys = {
  CropStage.unknown: 'unknown',
  CropStage.tillering: 'tillering',
  CropStage.jointing: 'jointing',
  CropStage.flagLeaf: 'flag_leaf',
  CropStage.heading: 'heading',
  CropStage.grainFill: 'grain_fill',
  CropStage.ripening: 'ripening',
};

String cropStageKey(CropStage s) => _stageKeys[s]!;
CropStage cropStageFromKey(String? k) =>
    _stageKeys.entries.firstWhere((e) => e.value == k, orElse: () => const MapEntry(CropStage.unknown, '')).key;

/// The variety's standing rust rating, as the farmer knows it.
enum VarietyResistance { unknown, susceptible, moderate, resistant }

/// Weather over the last few days, from [RustWeather].
enum WeatherRisk { unknown, favourable, unfavourable }

class RustContext {
  /// % of leaf area with rust, from the scan.
  final double severity;
  final CropStage stage;
  final VarietyResistance variety;
  final WeatherRisk weather;

  /// From farmer logs; null if no spray was logged.
  final int? daysSinceSpray;

  /// FRAC groups of the last spray, for rotation; empty if unknown.
  final Set<String> lastSprayFrac;

  const RustContext({
    required this.severity,
    this.stage = CropStage.unknown,
    this.variety = VarietyResistance.unknown,
    this.weather = WeatherRisk.unknown,
    this.daysSinceSpray,
    this.lastSprayFrac = const {},
  });
}

class _When {
  final double? severityMin;
  final double? severityMax;
  final Set<String>? stages;
  final Set<String>? variety;
  final Set<String>? weather;
  final int? daysSinceSprayMax;

  _When.fromJson(Map<String, dynamic> j)
      : severityMin = (j['severity_min'] as num?)?.toDouble(),
        severityMax = (j['severity_max'] as num?)?.toDouble(),
        stages = (j['stages'] as List?)?.cast<String>().toSet(),
        variety = (j['variety'] as List?)?.cast<String>().toSet(),
        weather = (j['weather'] as List?)?.cast<String>().toSet(),
        daysSinceSprayMax = j['days_since_spray_max'] as int? {
    final known = {'severity_min', 'severity_max', 'stages', 'variety', 'weather', 'days_since_spray_max'};
    final extra = j.keys.where((k) => !known.contains(k));
    if (extra.isNotEmpty) throw FormatException('Unknown rule condition(s): ${extra.join(', ')}');
  }

  bool matches(RustContext c) {
    if (severityMin != null && c.severity < severityMin!) return false;
    if (severityMax != null && c.severity > severityMax!) return false;
    if (stages != null && !stages!.contains(cropStageKey(c.stage))) return false;
    if (variety != null && !variety!.contains(c.variety.name)) return false;
    if (weather != null && !weather!.contains(c.weather.name)) return false;
    if (daysSinceSprayMax != null && (c.daysSinceSpray == null || c.daysSinceSpray! > daysSinceSprayMax!)) {
      return false;
    }
    return true;
  }
}

class RustRule {
  final String id;
  final _When _when;
  final SprayDecision decision;
  final int? rescoutDays;
  final String en;

  /// Urdu draft; empty falls back to [en].
  final String ur;

  /// One-line reason for the verdict card; the full text is under "Why".
  final String shortEn;
  final String shortUr;
  final List<String> sources;
  final String? basis;

  RustRule._(this.id, this._when, this.decision, this.rescoutDays, this.en, this.ur, this.shortEn, this.shortUr,
      this.sources, this.basis);

  factory RustRule.fromJson(Map<String, dynamic> j) => RustRule._(
        j['id'] as String,
        _When.fromJson((j['when'] as Map).cast<String, dynamic>()),
        _decision(j['decision'] as String),
        j['rescout_days'] as int?,
        j['en'] as String,
        j['ur'] as String? ?? '',
        j['short_en'] as String? ?? j['en'] as String,
        j['short_ur'] as String? ?? j['ur'] as String? ?? '',
        (j['sources'] as List).cast<String>(),
        j['basis'] as String?,
      );

  bool matches(RustContext c) => _when.matches(c);
}

class RustNote {
  final String id;
  final String en;
  final String ur;
  final List<String> sources;
  const RustNote(this.id, this.en, this.sources, {this.ur = ''});
}

class FungicideOption {
  final String id;
  final String active;
  final List<String> brands;
  final Set<String> frac;
  final String dose;
  final String doseUr;

  /// Per-acre amount in [unit] ('g' or 'ml'), for the dealer screen's total.
  final num amount;
  final String unit;
  final List<String> brandsUr;
  final String? doseNote;
  final String? doseNoteUr;

  /// Days to wait before harvest. Null: not verified for Pakistan, read the label.
  final int? phiDays;
  final List<String> sources;

  const FungicideOption({
    required this.id,
    required this.active,
    required this.brands,
    required this.frac,
    required this.dose,
    this.doseUr = '',
    required this.amount,
    required this.unit,
    this.brandsUr = const [],
    this.doseNote,
    this.doseNoteUr,
    this.phiDays,
    required this.sources,
  });

  factory FungicideOption.fromJson(Map<String, dynamic> j) => FungicideOption(
        id: j['id'] as String,
        active: j['active'] as String,
        brands: (j['brands'] as List).cast<String>(),
        frac: (j['frac'] as List).cast<String>().toSet(),
        dose: j['dose'] as String,
        doseUr: j['dose_ur'] as String? ?? '',
        amount: j['amount'] as num,
        unit: j['unit'] as String,
        brandsUr: (j['brands_ur'] as List?)?.cast<String>() ?? const [],
        doseNote: j['dose_note'] as String?,
        doseNoteUr: j['dose_note_ur'] as String?,
        phiDays: j['phi_days'] as int?,
        sources: (j['sources'] as List).cast<String>(),
      );
}

class RustAdvice {
  final RustRule rule;
  final List<RustNote> notes;

  /// Empty unless the decision is [SprayDecision.spray]. Different-FRAC
  /// products come first when the last spray's group is known.
  final List<FungicideOption> products;

  /// False until an agronomist signs off the rules file.
  final bool reviewed;

  const RustAdvice({required this.rule, required this.notes, required this.products, required this.reviewed});

  SprayDecision get decision => rule.decision;

  /// Every source the advice rests on, in order, without repeats.
  List<String> get sourceIds => {
        ...rule.sources,
        for (final n in notes) ...n.sources,
        for (final p in products) ...p.sources,
      }.toList();
}

/// A named Pakistani variety and its standing yellow-rust rating, so farmers
/// pick the name they know instead of a resistance level (UX audit 6.4).
class WheatVariety {
  final String id;
  final String en;
  final String ur;
  final VarietyResistance resistance;
  final List<String> sources;
  const WheatVariety({required this.id, required this.en, required this.ur, required this.resistance, required this.sources});

  factory WheatVariety.fromJson(Map<String, dynamic> j) => WheatVariety(
        id: j['id'] as String,
        en: j['en'] as String,
        ur: j['ur'] as String,
        resistance: VarietyResistance.values.byName(j['resistance'] as String),
        sources: (j['sources'] as List).cast<String>(),
      );
}

class RustWeatherThresholds {
  final double rhMin;
  final double tempMin;
  final double tempMax;
  final int minHours;
  final double rainMaxMm;
  final double hotC;

  const RustWeatherThresholds({
    this.rhMin = 92,
    this.tempMin = 4,
    this.tempMax = 16,
    this.minHours = 4,
    this.rainMaxMm = 0.1,
    this.hotC = 32,
  });

  factory RustWeatherThresholds.fromJson(Map<String, dynamic> j) => RustWeatherThresholds(
        rhMin: (j['rh_min'] as num).toDouble(),
        tempMin: (j['temp_min'] as num).toDouble(),
        tempMax: (j['temp_max'] as num).toDouble(),
        minHours: j['min_hours'] as int,
        rainMaxMm: (j['rain_max_mm'] as num).toDouble(),
        hotC: (j['hot_c'] as num).toDouble(),
      );
}

class RustRules {
  final List<RustRule> rules;
  final Map<String, RustNote> notes;
  final List<FungicideOption> products;
  final List<WheatVariety> varieties;
  final Map<String, String> sources;
  final RustWeatherThresholds weather;
  final String reviewedBy;

  RustRules._(this.rules, this.notes, this.products, this.varieties, this.sources, this.weather, this.reviewedBy) {
    if (rules.isEmpty) throw const FormatException('No rules');
    if (rules.last._when.matches(const RustContext(severity: 0)) == false) {
      // The last rule must be a catch-all so every context gets an answer.
      throw const FormatException('The last rule must have an empty `when` (catch-all)');
    }
    final cited = {
      for (final r in rules) ...r.sources,
      for (final n in notes.values) ...n.sources,
      for (final p in products) ...p.sources,
      for (final v in varieties) ...v.sources,
    };
    final missing = cited.where((s) => !sources.containsKey(s));
    if (missing.isNotEmpty) throw FormatException('Sources cited but not listed: ${missing.join(', ')}');
  }

  factory RustRules.parse(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    final notes = <String, RustNote>{};
    (j['notes'] as Map<String, dynamic>).forEach((k, v) {
      final m = v as Map<String, dynamic>;
      notes[k] = RustNote(k, m['en'] as String, (m['sources'] as List).cast<String>(), ur: m['ur'] as String? ?? '');
    });
    return RustRules._(
      (j['rules'] as List).map((e) => RustRule.fromJson(e as Map<String, dynamic>)).toList(),
      notes,
      (j['products'] as List).map((e) => FungicideOption.fromJson(e as Map<String, dynamic>)).toList(),
      ((j['varieties'] as List?) ?? const []).map((e) => WheatVariety.fromJson(e as Map<String, dynamic>)).toList(),
      (j['sources'] as Map<String, dynamic>).cast<String, String>(),
      RustWeatherThresholds.fromJson(j['weather'] as Map<String, dynamic>),
      j['reviewed_by'] as String? ?? '',
    );
  }

  WheatVariety? variety(String key) => varieties.where((v) => v.id == key).firstOrNull;

  /// What the farmer picked (a variety id, or a resistance level for "another"
  /// or "don't know") as a resistance level for the rules.
  VarietyResistance resistanceFor(String key) =>
      variety(key)?.resistance ??
      VarietyResistance.values.where((v) => v.name == key).firstOrNull ??
      VarietyResistance.unknown;

  FungicideOption? product(String? id) => products.where((p) => p.id == id).firstOrNull;

  RustAdvice advise(RustContext c) {
    final rule = rules.firstWhere((r) => r.matches(c));
    final out = <RustNote>[];
    void add(String id) {
      final n = notes[id];
      if (n != null) out.add(n);
    }

    var products = <FungicideOption>[];
    if (rule.decision == SprayDecision.spray) {
      add('patches_only');
      add('ask_officer');
      if (c.stage == CropStage.flagLeaf || c.stage == CropStage.heading) add('flag_leaf');
      if (c.variety == VarietyResistance.susceptible || c.variety == VarietyResistance.unknown) add('second_spray');
      products = List.of(this.products);
      if (c.lastSprayFrac.isNotEmpty) {
        // All the official products contain a group 3 triazole, so rotating
        // means adding a group the last spray lacked (e.g. a group 11 mix).
        bool adds(FungicideOption p) => p.frac.difference(c.lastSprayFrac).isNotEmpty;
        // Stable sort: products that add a group first, otherwise the file's order.
        final first = products.where(adds).toList();
        final rest = products.where((p) => !adds(p)).toList();
        products = [...first, ...rest];
        if (first.isNotEmpty && rest.isNotEmpty) add('rotate');
      }
      add('label');
    }
    // The Punjab sheets' advice for any rust: no extra nitrogen, use potash.
    if (c.severity > 0) add('nitrogen_potash');
    if (c.stage == CropStage.unknown && c.severity > 0) add('stage_unknown');

    return RustAdvice(rule: rule, notes: out, products: products, reviewed: reviewedBy.isNotEmpty);
  }
}
