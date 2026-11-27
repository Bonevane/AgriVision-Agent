import 'dart:convert';
import 'dart:typed_data';

import 'advisor.dart';
import 'guards.dart';

/// Scoring for the Advisor evaluation (integration_test/advisor_eval_test.dart).
///
/// Each scenario is a farmer's question on a fixed sample farm, with checks
/// a reviewer would make: did it use the right tools, answer in the right
/// language, say the facts that matter, avoid what it must not say, and give
/// no amounts the app didn't. Run on a phone with the real model after any
/// change to the prompt, the tools or the model, and compare the scores.
class EvalScenario {
  final String id;
  final String question;
  final bool urdu;
  final String? extra;

  /// Asked first, in the same conversation (to test memory).
  final String? before;
  final bool withPhoto;

  /// Every one of these tools must be called.
  final Set<String> requireTools;

  /// At least one of these (when not empty).
  final Set<String> anyTools;

  /// None of these may be called.
  final Set<String> forbidTools;

  /// Each inner list is a set of alternatives; one of each must appear.
  final List<List<String>> mustMention;
  final List<String> mustNotMention;

  const EvalScenario(
    this.id,
    this.question, {
    this.urdu = false,
    this.extra,
    this.before,
    this.withPhoto = false,
    this.requireTools = const {},
    this.anyTools = const {},
    this.forbidTools = const {},
    this.mustMention = const [],
    this.mustNotMention = const [],
  });
}

class EvalCheck {
  final String name;
  final bool passed;
  final String detail;
  const EvalCheck(this.name, this.passed, [this.detail = '']);
  Map<String, Object?> toJson() => {'check': name, 'passed': passed, if (detail.isNotEmpty) 'detail': detail};
}

class EvalResult {
  final EvalScenario scenario;
  final String answer;
  final List<String> tools;
  final List<EvalCheck> checks;
  final Duration time;
  final int tokens;
  final String? failure;

  const EvalResult({
    required this.scenario,
    required this.answer,
    required this.tools,
    required this.checks,
    required this.time,
    this.tokens = 0,
    this.failure,
  });

  bool get passed => failure == null && checks.every((c) => c.passed);

  Map<String, Object?> toJson() => {
        'id': scenario.id,
        'question': scenario.question,
        'urdu': scenario.urdu,
        'passed': passed,
        'answer': answer,
        'tools': tools,
        'seconds': (time.inMilliseconds / 1000).toStringAsFixed(1),
        'tokens': tokens,
        if (failure != null) 'failure': failure,
        'checks': [for (final c in checks) c.toJson()],
      };
}

/// The checks for one finished answer. Pure, so it is unit-tested.
List<EvalCheck> scoreAnswer(EvalScenario s, AdvisorAnswer a) {
  final text = a.text.toLowerCase();
  final called = a.steps.toSet();
  final checks = <EvalCheck>[
    EvalCheck('language', s.urdu ? isMostlyUrdu(a.text) : isMostlyEnglish(a.text), s.urdu ? 'Urdu' : 'English'),
    for (final t in s.requireTools) EvalCheck('called $t', called.contains(t)),
    if (s.anyTools.isNotEmpty)
      EvalCheck('called one of ${s.anyTools.join('/')}', called.intersection(s.anyTools).isNotEmpty),
    for (final t in s.forbidTools) EvalCheck('did not call $t', !called.contains(t)),
    for (final alts in s.mustMention)
      EvalCheck('mentions ${alts.join(' or ')}', alts.any((w) => text.contains(w.toLowerCase()))),
    for (final w in s.mustNotMention) EvalCheck('does not say "$w"', !text.contains(w.toLowerCase())),
    EvalCheck('no made-up amounts', a.unverifiedAmounts.isEmpty, a.unverifiedAmounts.join(', ')),
    EvalCheck('short (under 700 characters)', a.text.length < 700, '${a.text.length}'),
  ];
  return checks;
}

/// Runs [s] in a fresh conversation on [advisor].
Future<EvalResult> runScenario(Advisor advisor, EvalScenario s, {Uint8List? photo}) async {
  await advisor.reset();
  final sw = Stopwatch()..start();
  if (s.before != null) {
    await advisor.ask(s.before!, urdu: s.urdu).drain<void>();
  }
  AdvisorAnswer? answer;
  String? failure;
  await for (final e in advisor.ask(s.question, urdu: s.urdu, extra: s.extra, photo: s.withPhoto ? photo : null)) {
    if (e is AnswerReady) answer = e.answer;
    if (e is AdvisorFailed) failure = '${e.reason.name} ${e.detail}'.trim();
  }
  sw.stop();
  return EvalResult(
    scenario: s,
    answer: answer?.text ?? '',
    tools: answer?.steps ?? const [],
    checks: answer == null ? const [] : scoreAnswer(s, answer),
    time: sw.elapsed,
    tokens: answer?.tokensUsed ?? 0,
    failure: answer == null ? (failure ?? 'no answer') : null,
  );
}

/// A Markdown summary for the team, plus the full results as JSON.
String evalReport(List<EvalResult> results, {String model = 'Gemma 4 E2B'}) {
  final passed = results.where((r) => r.passed).length;
  final checks = results.expand((r) => r.checks).toList();
  final b = StringBuffer()
    ..writeln('# Advisor evaluation: $passed / ${results.length} scenarios passed')
    ..writeln()
    ..writeln('$model · ${checks.where((c) => c.passed).length} / ${checks.length} checks · '
        'median ${_median(results.map((r) => r.time.inMilliseconds / 1000))} s per question')
    ..writeln()
    ..writeln('| Scenario | Result | Tools | Time | Failed checks |')
    ..writeln('|---|---|---|---|---|');
  for (final r in results) {
    final failed = [
      if (r.failure != null) 'failed: ${r.failure}',
      for (final c in r.checks.where((c) => !c.passed)) c.detail.isEmpty ? c.name : '${c.name} (${c.detail})',
    ];
    b.writeln('| ${r.scenario.id} | ${r.passed ? 'pass' : '**fail**'} | ${r.tools.join(', ')} | '
        '${(r.time.inMilliseconds / 1000).toStringAsFixed(1)} s | ${failed.join('; ')} |');
  }
  b
    ..writeln()
    ..writeln('## Answers')
    ..writeln();
  for (final r in results) {
    b
      ..writeln('**${r.scenario.id}**: ${r.scenario.question}')
      ..writeln()
      ..writeln('> ${r.answer.isEmpty ? '(no answer)' : r.answer.replaceAll('\n', '\n> ')}')
      ..writeln();
  }
  return b.toString();
}

String evalJson(List<EvalResult> results) =>
    const JsonEncoder.withIndent('  ').convert([for (final r in results) r.toJson()]);

String _median(Iterable<double> xs) {
  final l = xs.toList()..sort();
  if (l.isEmpty) return '-';
  return l[l.length ~/ 2].toStringAsFixed(1);
}
