import 'dart:typed_data';

import '../agent/cobb_scale.dart';
import '../field/my_field.dart';
import '../logs/farm_log.dart';
import '../rules/rust_rules.dart';
import '../rules/rust_weather.dart';
import '../rules/weather_cache.dart';
import '../scan/scan_record.dart';
import '../scan/scan_store.dart';
import '../triage/triage_contract.dart';
import '../vision/rust_pipeline.dart';
import 'model.dart';

/// Everything the Advisor's tools can read. Built once by the home screen
/// from the same stores and rules the rest of the app uses, so the Advisor
/// never disagrees with a result screen. Every source is a function, so tests
/// swap in fakes.
class AdvisorContext {
  final RustRules rules;
  final DateTime Function() now;
  final Future<MyField?> Function() field;
  final FarmLogStore? diary;
  final ScanStore? scans;

  /// The phone's location (the system prompt shows if permission was never given).
  final Future<({double lat, double lon})?> Function() location;

  /// Why [location] last returned null, in words for the model; null if unknown.
  final String? Function() locationProblem;
  final Future<HourlyWeather?> Function(double lat, double lon) pastWeather;
  final Future<List<DayForecast>?> Function(double lat, double lon) forecast;

  /// Knowledge-base search; English queries only (the embedder is English).
  final Future<List<GuideHit>> Function(String englishQuery)? searchGuide;

  /// What a photo shows (the scan's triage model). Runs before [measureRust],
  /// as in a scan, so only a stripe rust photo gets a spray decision.
  final Future<TriageResult> Function(Uint8List photo)? classifyPhoto;

  /// Stripe rust measurement of a photo (the scan pipeline).
  final Future<RustPipelineResult> Function(Uint8List photo)? measureRust;

  /// Research build only: unvetted web results have no place in farmer advice.
  final Future<String> Function(String query)? webSearch;

  AdvisorContext({
    required this.rules,
    required this.field,
    this.diary,
    this.scans,
    Future<({double lat, double lon})?> Function()? location,
    String? Function()? locationProblem,
    Future<HourlyWeather?> Function(double lat, double lon)? pastWeather,
    Future<List<DayForecast>?> Function(double lat, double lon)? forecast,
    this.searchGuide,
    this.classifyPhoto,
    this.measureRust,
    this.webSearch,
    DateTime Function()? now,
  })  : now = now ?? DateTime.now,
        location = location ?? (() async => null),
        locationProblem = locationProblem ?? (() => null),
        // Saved weather: works offline, one network call per question.
        pastWeather = pastWeather ?? WeatherCache.shared.pastWeather,
        forecast = forecast ?? WeatherCache.shared.forecast;
}

/// One knowledge-base passage.
class GuideHit {
  final String id;
  final String topic;
  final String source;
  final String text;
  const GuideHit({required this.id, required this.topic, required this.source, required this.text});
}

/// What the current question carries besides its text.
class TurnInput {
  final Uint8List? photo;
  const TurnInput({this.photo});
}

/// A tool's answer: compact facts for the model, and optionally a card and
/// sources for the chat screen.
class ToolResult {
  final Map<String, Object?> forModel;
  final AdvisorCard? card;
  final List<GuideHit> sources;
  final bool failed;

  /// The app's own answer, used instead of the model's (a photo that is not
  /// stripe rust gets the photo check's result, never a spray verdict).
  final ({String en, String ur})? appAnswer;

  const ToolResult(this.forModel, {this.card, this.sources = const [], this.failed = false, this.appAnswer})
      : _error = null;
  const ToolResult.error(String message)
      : forModel = const {},
        card = null,
        sources = const [],
        failed = true,
        appAnswer = null,
        _error = message;

  final String? _error;
  Map<String, Object?> get payload => failed ? {'error': _error} : forModel;
}

/// Small structured things the chat screen draws under an answer.
sealed class AdvisorCard {
  const AdvisorCard();
}

class SprayCard extends AdvisorCard {
  final RustAdvice advice;
  const SprayCard(this.advice);
}

class WeatherCard extends AdvisorCard {
  final WeatherRisk risk;
  final List<DayForecast> days;
  const WeatherCard(this.risk, this.days);
}

class PhotoCard extends AdvisorCard {
  final Uint8List? overlayPng;
  final double rustPercent;
  final RustAdvice? advice;
  const PhotoCard({this.overlayPng, required this.rustPercent, this.advice});
}

abstract class AdvisorTool {
  ToolSpec get spec;
  String get name => spec.name;

  /// [args] come from the model and may be wrong: check everything.
  Future<ToolResult> run(Map<String, Object?> args, AdvisorContext c, TurnInput turn);
}

// ------------------------------------------------------------------ helpers

int _daysBetween(DateTime from, DateTime to) =>
    DateTime(to.year, to.month, to.day).difference(DateTime(from.year, from.month, from.day)).inDays;

String _decisionWords(SprayDecision d) => switch (d) {
      SprayDecision.spray => 'spray',
      SprayDecision.monitor => 'do not spray yet; keep watching',
      SprayDecision.noSpray => 'no spray needed',
    };

String _amount(FungicideOption p) {
  final n = p.amount == p.amount.roundToDouble() ? p.amount.toInt().toString() : '${p.amount}';
  return '$n ${p.unit}';
}

String _cut(String s, int max) => s.length <= max ? s : '${s.substring(0, max).trimRight()}…';

Future<ScanRecord?> _lastRustScan(AdvisorContext c) async =>
    (await c.scans?.list(limit: 20))?.where((r) => r.kind == ScanKind.rust).firstOrNull;

Future<WeatherRisk> _weatherRisk(AdvisorContext c) async {
  try {
    final loc = await c.location();
    if (loc == null) return WeatherRisk.unknown;
    final w = await c.pastWeather(loc.lat, loc.lon);
    return w == null ? WeatherRisk.unknown : assessRustWeather(w, c.rules.weather).risk;
  } catch (_) {
    return WeatherRisk.unknown;
  }
}

/// The app's spray rules on this farm's facts, with [severity] from a photo
/// or the last scan. Shared by get_spray_advice and check_photo.
Future<(RustAdvice, Map<String, Object?>)> _advise(AdvisorContext c, double severity, {ScanRecord? scan}) async {
  final now = c.now();
  final f = await c.field();
  var stage = f?.stageOn(now) ?? CropStage.unknown;
  if (stage == CropStage.unknown && scan != null) stage = cropStageFromKey(scan.cropStage);
  var variety = f != null && f.variety != 'unknown' ? f.variety : (scan?.variety ?? 'unknown');
  final spray = await c.diary?.lastSpray(now: now);
  final weather = await _weatherRisk(c);
  final advice = c.rules.advise(RustContext(
    severity: severity,
    stage: stage,
    variety: c.rules.resistanceFor(variety),
    weather: weather,
    daysSinceSpray: spray?.daysBefore(now),
    lastSprayFrac: c.rules.product(spray?.productId)?.frac ?? const {},
  ));
  final v = c.rules.variety(variety);
  final facts = <String, Object?>{
    'decision': _decisionWords(advice.decision),
    'reason': advice.rule.en,
    if (advice.products.isNotEmpty)
      'medicine': {
        'brand': advice.products.first.brands.isEmpty ? advice.products.first.active : advice.products.first.brands.first,
        'active_ingredient': advice.products.first.active,
        'dose_per_acre': _amount(advice.products.first),
      },
    if (advice.products.length > 1)
      'other_medicines': [
        for (final p in advice.products.skip(1).take(2)) p.brands.isEmpty ? p.active : p.brands.first,
      ],
    if (advice.rule.rescoutDays != null) 'check_field_again_in_days': advice.rule.rescoutDays,
    'notes': [for (final n in advice.notes) n.en],
    'based_on': {
      'rust_percent_of_leaf': double.parse(severity.toStringAsFixed(1)),
      'crop_stage': cropStageKey(stage).replaceAll('_', ' '),
      'variety': v == null ? (variety == 'unknown' ? 'not known' : 'other') : '${v.en} (${v.resistance.name})',
      'weather_last_3_days': switch (weather) {
        WeatherRisk.favourable => 'favours rust',
        WeatherRisk.unfavourable => 'does not favour rust',
        WeatherRisk.unknown => 'not known (no location or no internet)',
      },
      'last_spray': spray == null
          ? 'none logged'
          : '${spray.daysBefore(now)} days ago${c.rules.product(spray.productId) == null ? '' : ' with ${c.rules.product(spray.productId)!.brands.firstOrNull ?? spray.productId}'}',
    },
    'checked_by_agronomist': advice.reviewed,
  };
  return (advice, facts);
}

// ------------------------------------------------------------------ tools

class SprayAdviceTool extends AdvisorTool {
  static const noScanNote = 'No rust measurement yet. Tell the farmer to take a photo of a leaf with the Scan '
      'button; the app then says whether to spray, which medicine and how much. Do not guess a medicine or amount.';

  @override
  final spec = const ToolSpec(
    'get_spray_advice',
    'The app\'s fixed spray rules for stripe (yellow) rust, applied to this farm: '
        'whether to spray, which medicine and how much per acre. Uses the last leaf scan unless a rust '
        'percentage is given. Call this for any question about spraying, medicine, fungicide or dose.',
    {
      'type': 'object',
      'properties': {
        'rust_percent': {
          'type': 'number',
          'description': 'Percent of the leaf covered by rust, only if the farmer said it. Usually leave out.',
        },
      },
    },
  );

  @override
  Future<ToolResult> run(Map<String, Object?> args, AdvisorContext c, TurnInput turn) async {
    final given = (args['rust_percent'] as num?)?.toDouble();
    final scan = await _lastRustScan(c);
    final severity = given ?? scan?.rustPercent;
    if (severity == null || severity < 0 || severity > 100) {
      // Not a failure: the app needs a photo first, and says so.
      return const ToolResult({'rust_measured': false, 'tell_the_farmer': noScanNote});
    }
    final (advice, facts) = await _advise(c, severity, scan: given == null ? scan : null);
    if (given == null && scan != null) {
      facts['scan_was_days_ago'] = _daysBetween(scan.createdAt, c.now());
    }
    return ToolResult(facts, card: SprayCard(advice));
  }
}

class FarmRecordTool extends AdvisorTool {
  @override
  final spec = const ToolSpec(
    'get_farm_record',
    'This farm\'s records in the app: sowing date and crop stage, variety, acres, the diary of sprays, '
        'irrigation and fertiliser, and recent leaf scans. Call for "when did I...", "what did I spray", '
        '"my last scan", or anything about the farmer\'s own field.',
  );

  @override
  Future<ToolResult> run(Map<String, Object?> args, AdvisorContext c, TurnInput turn) async {
    final now = c.now();
    final f = await c.field();
    final stage = f?.stageOn(now);
    final logs = (await c.diary?.list()) ?? const <FarmLog>[];
    final scans = (await c.scans?.list(limit: 4)) ?? const <ScanRecord>[];
    return ToolResult({
      'field': f == null
          ? 'not set up in the app'
          : {
              if (f.sownOn != null) 'sown_days_ago': f.daysSinceSowing(now),
              if (stage != null) 'crop_stage_estimate': cropStageKey(stage).replaceAll('_', ' '),
              'variety': c.rules.variety(f.variety)?.en ?? (f.variety == 'unknown' ? 'not known' : 'other'),
              'acres': f.acres,
            },
      'diary': [
        for (final e in logs.take(6))
          {
            'what': e.activity.name,
            if (e.productId != null)
              'medicine': c.rules.product(e.productId)?.brands.firstOrNull ?? e.productId,
            'days_ago': e.daysBefore(now),
          },
      ],
      'scans': [
        for (final r in scans)
          {
            'days_ago': _daysBetween(r.createdAt, now),
            'finding': switch (r.kind) {
              ScanKind.rust => (r.rustPercent ?? 0) == 0 ? 'no stripe rust' : 'stripe rust',
              ScanKind.other => r.labelEn,
              ScanKind.retake => 'unclear photo',
            },
            if (r.kind == ScanKind.rust) 'rust_percent_of_leaf': double.parse((r.rustPercent ?? 0).toStringAsFixed(1)),
          },
      ],
    });
  }
}

class PhotoTool extends AdvisorTool {
  @override
  final spec = const ToolSpec(
    'check_photo',
    'Checks what the photo attached to this message shows (crop and problem, or asks for a better photo). '
        'For wheat stripe (yellow) rust it measures the rust and gives the app\'s spray decision. '
        'Call first whenever a photo is attached.',
  );

  @override
  Future<ToolResult> run(Map<String, Object?> args, AdvisorContext c, TurnInput turn) async {
    final photo = turn.photo;
    if (photo == null) {
      return const ToolResult.error('No photo is attached. Ask the farmer to add a leaf photo, or to scan from home.');
    }
    final classify = c.classifyPhoto;
    final measure = c.measureRust;
    if (classify == null || measure == null) {
      return const ToolResult.error('The photo checker is still loading. Ask again in a moment.');
    }
    try {
      // The same order as a scan: what is it, then (stripe rust only) how much.
      final t = await classify(photo);
      // The bundled placeholder model's answers are noise; a scan then checks
      // every photo for stripe rust, and so does this.
      if (!t.fromDummyModel && t.action != TriageAction.runRustPipeline) return photoCheckResult(t);
      final r = await measure(photo);
      final cobb = CobbScaleSeverity.fromRustPercentage(r.rustPercentage);
      final (advice, facts) = await _advise(c, r.rustPercentage);
      return ToolResult({
        'photo_check': 'wheat stripe rust',
        'rust_found': r.rustFound,
        'rust_percent_of_leaf': double.parse(r.rustPercentage.toStringAsFixed(1)),
        'severity': cobb.level.toLowerCase(),
        ...facts,
      }, card: PhotoCard(overlayPng: r.overlayPng, rustPercent: r.rustPercentage, advice: advice));
    } catch (e) {
      return ToolResult.error('The photo could not be checked ($e). Ask for a closer photo of one leaf in daylight.');
    }
  }
}

/// A photo that is not stripe rust: what the photo check found, and the app's
/// fixed answer. No spray decision, medicine or dose: the rules are for wheat
/// stripe rust only.
ToolResult photoCheckResult(TriageResult t) {
  final retake = t.action == TriageAction.retake;
  final notALeaf = retake && !t.isUnsure;
  final a = t.advice;
  final checked = a != null && a.checkedBy.isNotEmpty;
  String withNote(String text, String note) => text.isEmpty || checked ? text : '$text $note';
  final en = retake
      ? (notALeaf
          ? 'This photo does not look like a crop leaf. Take a close photo of one leaf in daylight and send it again.'
          : 'The app could not tell what this photo shows. Take a close, sharp photo of one leaf in daylight and send it again.')
      : [
          'The photo check found: ${t.top.en}.',
          if (a != null) withNote(a.en, _uncheckedEn),
          'The app\'s spray decision is for wheat stripe (yellow) rust only, so it gives no spray verdict for this photo.',
        ].join(' ');
  final ur = retake
      ? (notALeaf
          ? 'یہ تصویر فصل کے پتے کی نہیں لگتی۔ دن کی روشنی میں ایک پتے کی قریب سے تصویر لیں اور دوبارہ بھیجیں۔'
          : 'ایپ یہ نہیں بتا سکی کہ اس تصویر میں کیا ہے۔ دن کی روشنی میں ایک پتے کی قریب سے صاف تصویر لیں اور دوبارہ بھیجیں۔')
      : [
          'تصویر کی جانچ کا نتیجہ: ${t.top.ur}۔',
          if (a != null && a.ur.isNotEmpty) withNote(a.ur, _uncheckedUr),
          'ایپ کا سپرے کا فیصلہ صرف گندم کی پیلی کنگی کے لیے ہے، اس لیے اس تصویر پر سپرے کا فیصلہ نہیں دیا جاتا۔',
        ].join(' ');
  return ToolResult({
    'photo_check': retake ? (notALeaf ? 'not a crop leaf' : 'unclear photo') : t.top.en,
    'spray_decision': 'none: the app\'s spray rules are for wheat stripe rust only',
    'tell_the_farmer': en,
  }, appAnswer: (en: en, ur: ur));
}

const _uncheckedEn = 'General guidance, not yet checked by an agronomist.';
const _uncheckedUr = 'یہ عام رہنمائی ہے، ابھی کسی زرعی ماہر نے اس کی جانچ نہیں کی۔';

class GuideTool extends AdvisorTool {
  static final _nonLatin = RegExp(r'[\u0600-\u06FF]');

  /// Farmers' names for the wheat rusts and the guide's (same pathogens).
  static const _guideNames = {'brown rust': 'leaf rust', 'yellow rust': 'stripe rust', 'black rust': 'stem rust'};

  @override
  final spec = const ToolSpec(
    'search_guide',
    'Searches the app\'s checked wheat farming guide (Pakistan): rust and other diseases, varieties, '
        'fungicide groups, spraying practice, fertiliser, irrigation. The query MUST be in English, even when '
        'the farmer writes in Urdu: translate first.',
    {
      'type': 'object',
      'properties': {
        'query': {'type': 'string', 'description': 'Short English search query, e.g. "brown rust symptoms"'},
      },
      'required': ['query'],
    },
  );

  @override
  Future<ToolResult> run(Map<String, Object?> args, AdvisorContext c, TurnInput turn) async {
    final query = (args['query'] as String? ?? '').trim();
    if (query.isEmpty) return const ToolResult.error('Give a short English query.');
    if (_nonLatin.hasMatch(query)) {
      return const ToolResult.error('The query is not in English. Translate it to English and call search_guide again.');
    }
    final search = c.searchGuide;
    if (search == null) return const ToolResult.error('The guide is still loading. Ask again in a moment.');
    // Farmers' names for the rusts are not the guide's: on the phone, "brown rust symptoms" got
    // the passage contrasting stripe and leaf rust, and the model described stripe rust.
    final lower = query.toLowerCase();
    final names = [
      for (final e in _guideNames.entries)
        if (lower.contains(e.key) && !lower.contains(e.value)) e,
    ];
    final hits = (await search(names.isEmpty ? query : '$query (${names.map((e) => e.value).join(', ')})'))
        .take(3)
        .toList();
    if (hits.isEmpty) {
      return const ToolResult({'found': 'nothing relevant in the guide'});
    }
    return ToolResult({
      if (names.isNotEmpty)
        'names': [for (final e in names) 'The guide calls ${e.key} "${e.value}": it is the same disease.'],
      'passages': [
        for (final h in hits) {'id': h.id, 'topic': h.topic, 'text': _cut(h.text, 600)},
      ],
    }, sources: hits);
  }
}

class WeatherTool extends AdvisorTool {
  @override
  final spec = const ToolSpec(
    'get_weather',
    'Weather at the farm: whether the last 3 days favoured stripe rust, and rain and temperature for the '
        'next 5 days. Call for questions about rain, weather, irrigation timing or when to spray.',
  );

  static const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  @override
  Future<ToolResult> run(Map<String, Object?> args, AdvisorContext c, TurnInput turn) async {
    final loc = await c.location();
    if (loc == null) {
      return ToolResult.error('The phone\'s location could not be read: '
          '${c.locationProblem() ?? 'location may be off or not allowed in the phone settings'}. Weather needs it. '
          'Tell the farmer exactly this reason; do not say permission is missing unless it says so.');
    }
    final past = await c.pastWeather(loc.lat, loc.lon);
    final days = await c.forecast(loc.lat, loc.lon);
    if (past == null && days == null) {
      return const ToolResult.error('No internet connection, so no weather. Everything else works offline.');
    }
    final rust = past == null ? null : assessRustWeather(past, c.rules.weather);
    final today = DateTime(c.now().year, c.now().month, c.now().day);
    final savedAt = past?.savedAt;
    return ToolResult({
      if (savedAt != null)
        'offline_note': 'No internet now: this is the weather the phone saved '
            '${c.now().difference(savedAt).inHours} hours ago. Say so in one short phrase.',
      if (rust != null)
        'rust_weather_last_3_days': switch (rust.risk) {
          WeatherRisk.favourable =>
            'favours rust: ${rust.longestRunHours} cool, very humid hours in a row (dew). Check the field within 3 days.',
          WeatherRisk.unfavourable => 'does not favour rust',
          WeatherRisk.unknown => 'not known',
        },
      if (days != null)
        'next_days': [
          for (final d in days)
            {
              'day': _daysBetween(today, d.day) == 0
                  ? 'today'
                  : _daysBetween(today, d.day) == 1
                      ? 'tomorrow'
                      : _weekdays[d.day.weekday - 1],
              if (d.rainMm != null) 'rain_mm': double.parse(d.rainMm!.toStringAsFixed(1)),
              if (d.rainChance != null) 'rain_chance_percent': d.rainChance,
              if (d.minC != null) 'min_c': d.minC!.round(),
              if (d.maxC != null) 'max_c': d.maxC!.round(),
            },
        ],
    }, card: WeatherCard(rust?.risk ?? WeatherRisk.unknown, days ?? const []));
  }
}

/// Research build only.
class WebSearchTool extends AdvisorTool {
  @override
  final spec = const ToolSpec(
    'web_search',
    'Searches the internet. Only for things the guide does not cover. Results are not checked.',
    {
      'type': 'object',
      'properties': {
        'query': {'type': 'string'},
      },
      'required': ['query'],
    },
  );

  @override
  Future<ToolResult> run(Map<String, Object?> args, AdvisorContext c, TurnInput turn) async {
    final q = (args['query'] as String? ?? '').trim();
    final search = c.webSearch;
    if (q.isEmpty || search == null) return const ToolResult.error('Web search is not available.');
    try {
      return ToolResult({'results': _cut(await search(q), 1500)});
    } catch (e) {
      return ToolResult.error('Web search failed: $e');
    }
  }
}

/// The farmer build's tools. [web] adds web search (research build).
List<AdvisorTool> advisorTools({bool web = false}) => [
      SprayAdviceTool(),
      FarmRecordTool(),
      PhotoTool(),
      GuideTool(),
      WeatherTool(),
      if (web) WebSearchTool(),
    ];
