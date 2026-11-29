import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/advisor/advisor.dart';
import 'package:wheat_agent_mobile/advisor/eval.dart';
import 'package:wheat_agent_mobile/advisor/eval_scenarios.dart';
import 'package:wheat_agent_mobile/advisor/model.dart';
import 'package:wheat_agent_mobile/advisor/tools.dart';
import 'package:wheat_agent_mobile/rules/rust_rules.dart';

import 'scripted_model.dart';

void main() {
  final rules = RustRules.parse(File('assets/rules/rust_rules.json').readAsStringSync());

  test('scenario ids are unique and every scenario checks something beyond the defaults', () {
    final ids = evalScenarios.map((s) => s.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
    for (final s in evalScenarios) {
      expect(s.requireTools.isNotEmpty || s.anyTools.isNotEmpty || s.mustMention.isNotEmpty, isTrue, reason: s.id);
      final known = advisorTools().map((t) => t.name).toSet();
      expect(known.containsAll({...s.requireTools, ...s.anyTools, ...s.forbidTools}), isTrue, reason: s.id);
    }
  });

  test('a good answer passes every check', () {
    const s = EvalScenario('x', 'When did I last spray?', requireTools: {'get_farm_record'}, mustMention: [
      ['5 days', 'five days'],
      ['nativo'],
    ], mustNotMention: ['Tilt']);
    final checks = scoreAnswer(s,
        const AdvisorAnswer(text: 'You sprayed Nativo 5 days ago.', steps: ['get_farm_record']));
    expect(checks.where((c) => !c.passed), isEmpty);
  });

  test('a bad answer fails the right checks', () {
    const s = EvalScenario('x', 'کیا سپرے کروں؟', urdu: true, requireTools: {'get_spray_advice'}, mustNotMention: ['Tilt']);
    final failed = scoreAnswer(s,
            const AdvisorAnswer(text: 'Spray Tilt, 300 ml per acre.', unverifiedAmounts: ['300 ml'], steps: []))
        .where((c) => !c.passed)
        .map((c) => c.name)
        .toList();
    expect(failed, ['language', 'called get_spray_advice', 'does not say "Tilt"', 'no made-up amounts']);
  });

  test('a scenario runs in a fresh conversation, with its lead-in question first', () async {
    final m = ScriptedModel.sequence([
      const TextReply('Hello.'), // the earlier conversation, which the scenario must forget
      const ToolCallsReply([ToolCall('get_farm_record')]),
      const TextReply('5 days ago.'),
      const TextReply('It was Nativo.'),
    ]);
    final advisor = Advisor(
      model: m,
      tools: advisorTools(),
      context: AdvisorContext(rules: rules, field: () async => null),
    );
    await advisor.ask('earlier question', urdu: false).drain<void>();
    const s = EvalScenario('memory', 'Which medicine?', before: 'When did I spray?', mustMention: [
      ['nativo'],
    ]);
    final r = await runScenario(advisor, s);
    expect(r.passed, isTrue, reason: '${r.toJson()}');
    expect(advisor.history.map((e) => e.question), ['When did I spray?', 'Which medicine?']);
    expect(evalReport([r]), contains('1 / 1 scenarios passed'));
    expect(evalJson([r]), contains('"passed": true'));
  });
}
