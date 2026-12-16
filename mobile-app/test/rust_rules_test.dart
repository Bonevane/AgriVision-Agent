import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';
import 'package:wheat_agent_mobile/rules/rust_weather.dart';

void main() {
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());

  String rule(RustContext c) => rules.advise(c).rule.id;
  RustContext ctx({
    double severity = 0,
    CropStage stage = CropStage.jointing,
    VarietyResistance variety = VarietyResistance.unknown,
    WeatherRisk weather = WeatherRisk.unknown,
    int? daysSinceSpray,
    Set<String> lastFrac = const {},
  }) =>
      RustContext(
        severity: severity,
        stage: stage,
        variety: variety,
        weather: weather,
        daysSinceSpray: daysSinceSpray,
        lastSprayFrac: lastFrac,
      );

  group('every rule fires where it should', () {
    test('no_rust_risky_weather', () {
      final a = rules.advise(ctx(weather: WeatherRisk.favourable));
      expect(a.rule.id, 'no_rust_risky_weather');
      expect(a.decision, SprayDecision.monitor);
      expect(a.rule.rescoutDays, 3);
    });
    test('no_rust', () {
      expect(rule(ctx()), 'no_rust');
      expect(rules.advise(ctx()).decision, SprayDecision.noSpray);
      expect(rule(ctx(weather: WeatherRisk.unfavourable)), 'no_rust');
    });
    test('too_late: grain fill and ripening never spray, even when severe', () {
      for (final s in [CropStage.grainFill, CropStage.ripening]) {
        final a = rules.advise(ctx(severity: 60, stage: s, variety: VarietyResistance.susceptible));
        expect(a.rule.id, 'too_late');
        expect(a.decision, SprayDecision.noSpray);
        expect(a.products, isEmpty);
      }
    });
    test('recent_spray: within 13 days monitors, day 14 can spray again', () {
      expect(rule(ctx(severity: 30, daysSinceSpray: 0)), 'recent_spray');
      expect(rule(ctx(severity: 30, daysSinceSpray: 13)), 'recent_spray');
      expect(rule(ctx(severity: 30, daysSinceSpray: 14)), 'spray');
    });
    test('spray at 5% for every variety: the official sheets give no separate line for resistant ones', () {
      for (final v in VarietyResistance.values) {
        expect(rule(ctx(severity: 5, variety: v)), 'spray');
        expect(rule(ctx(severity: 4.9, variety: v)), 'below_threshold');
      }
      expect(rule(ctx(severity: 30, stage: CropStage.tillering, variety: VarietyResistance.resistant)), 'spray');
    });
    test('below_threshold_risky_weather', () {
      expect(rule(ctx(severity: 1, weather: WeatherRisk.favourable)), 'below_threshold_risky_weather');
    });
    test('below_threshold', () {
      final a = rules.advise(ctx(severity: 1));
      expect(a.rule.id, 'below_threshold');
      expect(a.decision, SprayDecision.monitor);
    });
    test('every rule in the file is reachable by some test above', () {
      expect(rules.rules.map((r) => r.id).toSet(), {
        'no_rust_risky_weather', 'no_rust', 'too_late', 'recent_spray', 'spray',
        'below_threshold_risky_weather', 'below_threshold',
      });
    });
  });

  group('notes and products', () {
    test('a spray lists products and the patches, label and second-spray notes', () {
      final a = rules.advise(ctx(severity: 20, variety: VarietyResistance.susceptible));
      expect(a.products, isNotEmpty);
      final ids = a.notes.map((n) => n.id);
      expect(ids, containsAll(['patches_only', 'ask_officer', 'label', 'second_spray', 'nitrogen_potash']));
      expect(ids, isNot(contains('flag_leaf')));
    });
    test('flag leaf note at flag leaf and heading', () {
      for (final s in [CropStage.flagLeaf, CropStage.heading]) {
        expect(rules.advise(ctx(severity: 20, stage: s)).notes.map((n) => n.id), contains('flag_leaf'));
      }
    });
    test('no second-spray note for resistant varieties', () {
      final a = rules.advise(ctx(severity: 20, variety: VarietyResistance.resistant));
      expect(a.notes.map((n) => n.id), isNot(contains('second_spray')));
    });
    test('no products unless spraying', () {
      expect(rules.advise(ctx(severity: 1)).products, isEmpty);
      expect(rules.advise(ctx(severity: 30, daysSinceSpray: 3)).products, isEmpty);
    });
    test('after a triazole-only spray, products that add group 11 come first', () {
      final a = rules.advise(ctx(severity: 20, lastFrac: {'3'}, daysSinceSpray: 20));
      expect(a.products.take(2).every((p) => p.frac.contains('11')), isTrue);
      expect(a.products.last.frac, {'3'});
      expect(a.notes.map((n) => n.id), contains('rotate'));
    });
    test('no rotate note when no product adds a group the last spray lacked', () {
      final a = rules.advise(ctx(severity: 20, lastFrac: {'3', '11'}, daysSinceSpray: 20));
      expect(a.products.map((p) => p.id), rules.products.map((p) => p.id));
      expect(a.notes.map((n) => n.id), isNot(contains('rotate')));
    });
    test('any rust gets the nitrogen and potash advice; no rust does not', () {
      expect(rules.advise(ctx(severity: 1)).notes.map((n) => n.id), contains('nitrogen_potash'));
      expect(rules.advise(ctx()).notes.map((n) => n.id), isNot(contains('nitrogen_potash')));
    });
    test('unknown stage asks for it when there is rust', () {
      expect(rules.advise(ctx(severity: 3, stage: CropStage.unknown)).notes.map((n) => n.id),
          contains('stage_unknown'));
      expect(rules.advise(ctx(stage: CropStage.unknown)).notes, isEmpty);
    });
    test('products, doses and waiting days are the Punjab Agriculture Department\'s', () {
      expect({for (final p in rules.products) p.id: (p.dose, p.phiDays)}, {
        'propiconazole': ('200 ml per acre', 30),
        'triadimefon': ('100 g per acre', 20),
        'azoxy_difeno': ('200 ml per acre', 28),
        'nativo': ('65 g per acre', 40),
      });
      for (final p in rules.products) {
        expect(p.sources, contains('rv4_0142'), reason: p.id);
      }
    });
    test('no rule rests on team judgement', () {
      expect(rules.rules.where((r) => r.basis != null), isEmpty);
    });
    test('not reviewed until reviewed_by is filled in', () {
      expect(rules.advise(ctx()).reviewed, rules.reviewedBy.isNotEmpty);
    });
    test('every source cited is in the bundled knowledge base', () {
      final kb = Directory('assets/rag/v4')
          .listSync()
          .whereType<File>()
          .map((f) => f.readAsStringSync())
          .join('\n');
      for (final id in rules.sources.keys.where((k) => k.startsWith('rv4_'))) {
        expect(kb.contains('$id,'), isTrue, reason: '$id not found in assets/rag/v4');
      }
      // Variety ratings come from the knowledge base's variety table.
      final table = File('assets/rag/v4/pakistan_variety_table.csv').readAsStringSync();
      for (final v in rules.varieties) {
        expect(table.contains(v.en.split('-').first), isTrue, reason: '${v.en} not in the variety table');
      }
    });
  });

  group('rules file checks', () {
    const base = '"notes":{},"products":[],"sources":{},"weather":{"rh_min":92,"temp_min":4,"temp_max":16,"min_hours":4,"rain_max_mm":0.1,"hot_c":32}';
    test('needs a catch-all last rule', () {
      expect(
        () => RustRules.parse('{"rules":[{"id":"a","when":{"severity_min":5},"decision":"spray","en":"x","sources":[]}],$base}'),
        throwsFormatException,
      );
    });
    test('rejects misspelt conditions', () {
      expect(
        () => RustRules.parse('{"rules":[{"id":"a","when":{"severity_minn":5},"decision":"spray","en":"x","sources":[]}],$base}'),
        throwsFormatException,
      );
    });
    test('rejects sources that are not listed', () {
      expect(
        () => RustRules.parse('{"rules":[{"id":"a","when":{},"decision":"monitor","en":"x","sources":["rv4_9999"]}],$base}'),
        throwsFormatException,
      );
    });
  });

  group('weather: El Jarroudi infection events', () {
    const t = RustWeatherThresholds();
    HourlyWeather hours(List<(double, double, double)> h) => HourlyWeather(
          tempC: [for (final e in h) e.$1],
          rh: [for (final e in h) e.$2],
          rainMm: [for (final e in h) e.$3],
        );

    test('4 cool, damp, dry hours in a row is an infection event', () {
      final r = assessRustWeather(hours([(20, 60, 0), for (var i = 0; i < 4; i++) (10, 95, 0), (20, 60, 0)]), t);
      expect(r.risk, WeatherRisk.favourable);
      expect(r.longestRunHours, 4);
    });
    test('3 hours is not enough', () {
      expect(assessRustWeather(hours([for (var i = 0; i < 3; i++) (10, 95, 0)]), t).risk, WeatherRisk.unfavourable);
    });
    test('a broken run does not count', () {
      final h = [(10.0, 95.0, 0.0), (10.0, 95.0, 0.0), (10.0, 80.0, 0.0), (10.0, 95.0, 0.0), (10.0, 95.0, 0.0)];
      expect(assessRustWeather(hours(h), t).risk, WeatherRisk.unfavourable);
    });
    test('rain washes spores off: wet hours break the run', () {
      expect(assessRustWeather(hours([for (var i = 0; i < 6; i++) (10, 95, 2)]), t).risk, WeatherRisk.unfavourable);
    });
    test('too warm or too cold does not count', () {
      expect(assessRustWeather(hours([for (var i = 0; i < 6; i++) (20, 95, 0)]), t).risk, WeatherRisk.unfavourable);
      expect(assessRustWeather(hours([for (var i = 0; i < 6; i++) (2, 95, 0)]), t).risk, WeatherRisk.unfavourable);
    });
    test('no data is unknown; hot days are flagged', () {
      expect(assessRustWeather(hours([]), t).risk, WeatherRisk.unknown);
      expect(assessRustWeather(hours([(33, 30, 0)]), t).hot(t), isTrue);
    });
    test('file thresholds match the model', () {
      expect(rules.weather.rhMin, 92);
      expect(rules.weather.minHours, 4);
    });
  });
}
