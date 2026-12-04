import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/field/my_field.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';

/// The paper's case set (paper/cases) is built offline by a Python port of
/// the spray rules and the crop-stage estimate. This checks the port gives
/// the app's answers on every case, so the paper measures the app.
void main() {
  final fixture = File('../paper/cases/rule_parity.json');
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());

  test('Python rules port matches RustRules.advise and estimateCropStage', () {
    if (!fixture.existsSync()) {
      markTestSkipped('paper/cases/rule_parity.json not found');
      return;
    }
    final items = (jsonDecode(fixture.readAsStringSync()) as List).cast<Map<String, dynamic>>();
    var checked = 0;
    for (final it in items) {
      final id = it['case_id'];
      if (it.containsKey('input')) {
        final i = it['input'] as Map<String, dynamic>;
        final a = rules.advise(RustContext(
          severity: (i['severity'] as num).toDouble(),
          stage: cropStageFromKey(i['stage'] as String),
          variety: VarietyResistance.values.byName(i['variety'] as String),
          weather: WeatherRisk.values.byName(i['weather'] as String),
          daysSinceSpray: i['days_since_spray'] as int?,
          lastSprayFrac: (i['last_spray_frac'] as List).cast<String>().toSet(),
        ));
        expect(a.rule.id, it['rule'], reason: '$id rule');
        expect(a.products.map((p) => p.id).toList(), it['products'], reason: '$id products');
        expect(a.notes.map((n) => n.id).toList(), it['notes'], reason: '$id notes');
      } else {
        final stage = estimateCropStage(DateTime.parse(it['sown_on'] as String), DateTime.parse(it['day'] as String));
        expect(stage == null ? null : cropStageKey(stage), it['stage'], reason: '$id stage');
      }
      checked++;
    }
    expect(checked, greaterThan(100));
  });
}
