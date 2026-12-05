import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../llm/gemma_runtime.dart';
import '../rules/rust_rules.dart';
import 'guards.dart';
import 'locked.dart';
import 'model.dart';
import 'prompt.dart';
import 'tools.dart';

/// What happens while the Advisor answers, for the chat screen to show live.
sealed class AdvisorEvent {
  const AdvisorEvent();
}

/// The model asked for a tool and it is running.
class StepStarted extends AdvisorEvent {
  final String tool;
  final Map<String, Object?> args;
  const StepStarted(this.tool, this.args);
}

class StepDone extends AdvisorEvent {
  final String tool;
  final ToolResult result;
  const StepDone(this.tool, this.result);
}

class AnswerReady extends AdvisorEvent {
  final AdvisorAnswer answer;
  const AnswerReady(this.answer);
}

class AdvisorFailed extends AdvisorEvent {
  final AdvisorFailure reason;
  final String detail;
  const AdvisorFailed(this.reason, [this.detail = '']);
}

enum AdvisorFailure {
  /// Already answering another question.
  busy,

  /// The farmer pressed stop.
  stopped,

  /// One step took longer than [AdvisorConfig.stepTimeout].
  timeout,

  /// The model kept asking for tools instead of answering.
  tooManySteps,

  /// The model or the native runtime failed.
  model,
}

class AdvisorAnswer {
  final String text;

  /// Guide passages the answer drew on.
  final List<GuideHit> sources;

  /// Verdict, weather or photo cards from the tools this turn.
  final List<AdvisorCard> cards;

  /// Amounts in the answer that no tool gave: shown with a warning.
  final List<String> unverifiedAmounts;

  /// Tools called, in order.
  final List<String> steps;

  /// Tokens in use after this answer, out of [AdvisorConfig.contextTokens].
  final int tokensUsed;

  const AdvisorAnswer({
    required this.text,
    this.sources = const [],
    this.cards = const [],
    this.unverifiedAmounts = const [],
    this.steps = const [],
    this.tokensUsed = 0,
  });
}

class AdvisorConfig {
  /// Must match the model's context window (GemmaModel.contextTokens).
  final int contextTokens;

  /// Room kept free for one more question: the question, up to three tool
  /// results and the answer. When less is free, the conversation is compacted.
  final int reserveTokens;

  /// Share of the context that replayed earlier exchanges may take.
  final double replayShare;

  /// Model steps (tool rounds plus the answer) per question.
  final int maxSteps;
  final Duration stepTimeout;

  const AdvisorConfig({
    this.contextTokens = gemmaContextTokens,
    this.reserveTokens = advisorReserveTokens,
    this.replayShare = advisorReplayShare,
    this.maxSteps = 4,
    this.stepTimeout = const Duration(seconds: 120),
  });
}

/// A finished question and answer, kept for replay after compaction.
class Exchange {
  final String question;
  final String answer;
  const Exchange(this.question, this.answer);
}

/// The Advisor: a small, strict tool-using loop around the on-device model.
///
/// Per question: make sure the conversation fits (compact it if not), send
/// the question with a language reminder, run the tools the model asks for
/// (each checked and capped), then check the answer: no markdown, the right
/// language, not empty, and no amounts the tools didn't give.
class Advisor {
  final AdvisorModel model;
  final List<AdvisorTool> tools;
  final AdvisorContext context;
  final AdvisorConfig config;

  Advisor({required this.model, required this.tools, required this.context, this.config = const AdvisorConfig()});

  AdvisorSession? _session;
  String? _sessionSystem;
  int _used = 0;
  final _history = <Exchange>[];
  bool _busy = false;
  bool _stopRequested = false;

  List<Exchange> get history => List.unmodifiable(_history);
  bool get busy => _busy;

  /// Tokens the current conversation holds in the model.
  int get tokensUsed => _used;

  Future<void> stop() async {
    if (!_busy) return;
    _stopRequested = true;
    await _session?.stop();
  }

  /// Forgets the conversation (a "new conversation" button).
  Future<void> reset() async {
    _history.clear();
    await _dropSession();
  }

  Future<void> _dropSession() async {
    final s = _session;
    _session = null;
    _sessionSystem = null;
    _used = 0;
    try {
      await s?.close();
    } catch (_) {}
  }

  Stream<AdvisorEvent> ask(String question, {required bool urdu, Uint8List? photo, String? extra}) async* {
    if (_busy) {
      yield const AdvisorFailed(AdvisorFailure.busy);
      return;
    }
    _busy = true;
    _stopRequested = false;
    try {
      yield* _ask(question, urdu: urdu, photo: photo, extra: extra);
    } finally {
      _busy = false;
    }
  }

  Stream<AdvisorEvent> _ask(String question, {required bool urdu, Uint8List? photo, String? extra}) async* {
    final turn = TurnInput(photo: photo);
    final specs = [for (final t in tools) t.spec];
    late AdvisorSession s;
    String? english;
    try {
      final system = advisorSystemPrompt(
        urdu: urdu,
        farm: farmSummary(field: await context.field(), rules: context.rules, now: context.now()),
        now: context.now(),
        tools: specs,
      );
      // Gemma reads an Urdu question better in English: it misread "how does
      // yellow rust spread?" as off-topic. A short side conversation puts it
      // into English first; the farmer's own words still go along.
      english = urdu ? await _inEnglish(question) : null;
      s = await _sessionFor(system, specs);
      final prompt = [
        if (extra != null && extra.trim().isNotEmpty) extra.trim(),
        if (photo != null) 'A leaf photo is attached.',
        question.trim(),
        if (english != null) '(In English: $english)',
        // Gemma 4 E2B makes no tool calls at all when asked to answer in Urdu
        // (0 of 30 dev cases in the paper's harness; 6 of 8 when asked for
        // English). So the tools run in English and the answer is put into
        // Urdu afterwards (_toUrdu), checked.
        urdu ? '(The farmer asked in Urdu. Reply in English; the app puts your reply into Urdu.)' : '(Answer in English.)',
      ].join('\n\n');
      await _add(s, () => s.addUser(prompt), prompt);
    } catch (e) {
      await _dropSession();
      yield AdvisorFailed(AdvisorFailure.model, '$e');
      return;
    }

    final steps = <String>[];
    final seen = <String>{};
    final outputs = <String>[];
    final sources = <GuideHit>[];
    final cards = <AdvisorCard>[];
    String? text;
    var nudged = false;
    var announcedNudge = false;
    var guided = false;

    for (var step = 0; step < config.maxSteps + 1 && text == null; step++) {
      final ModelReply reply;
      try {
        reply = await _generate(s);
      } on _Stopped {
        yield const AdvisorFailed(AdvisorFailure.stopped);
        return;
      } on TimeoutException {
        await _dropSession();
        yield const AdvisorFailed(AdvisorFailure.timeout);
        return;
      } catch (e) {
        await _dropSession();
        yield AdvisorFailed(AdvisorFailure.model, '$e');
        return;
      }

      // A tool call written out as text ("get_spray_advice{rust_percent:0.35}") is run as a call.
      var next = reply;
      if (next is TextReply) {
        final tc = textToolCall(next.text, {for (final t in tools) t.name});
        if (tc != null) next = ToolCallsReply([ToolCall(tc.name, tc.args)]);
      }
      switch (next) {
        case TextReply(text: final t):
          // "I need to check the weather first" or "please call get_farm_record"
          // with no call: once, ask for the call.
          if (!announcedNudge && step < config.maxSteps && (announcesToolUse(t) || mentionsToolName(t))) {
            announcedNudge = true;
            const nudge = 'Do not say you will check: call the tool now, then answer the farmer.';
            await _add(s, () => s.addUser(nudge), nudge);
            continue;
          }
          // A rust or variety question answered from memory: once, the app
          // searches the guide itself and asks for an answer from it. On the
          // phone Gemma told an Urdu farmer that yellow rust spreads by seed.
          final query = english ?? question;
          if (!guided && steps.isEmpty && step < config.maxSteps && asksForGuide(question) && isMostlyEnglish(query)) {
            final tool = tools.where((x) => x.name == 'search_guide').firstOrNull;
            if (tool != null) {
              guided = true;
              final args = {'query': query};
              yield StepStarted(tool.name, args);
              ToolResult result;
              try {
                result = await tool.run(args, context, turn);
              } catch (e) {
                result = ToolResult.error('The tool failed: $e');
              }
              steps.add(tool.name);
              sources.addAll(result.sources);
              final json = jsonEncode(result.payload);
              outputs.add(json);
              yield StepDone(tool.name, result);
              if (result.sources.isNotEmpty) {
                final ask = 'The app searched the guide for you. Guide passages: $json\n\n'
                    'Answer the farmer from these passages only, in 2 to 4 short sentences, in English.';
                await _add(s, () => s.addUser(ask), ask);
                continue;
              }
            }
          }
          text = t;
        case ToolCallsReply(:final calls):
          if (step >= config.maxSteps - 1) {
            if (nudged) {
              await _dropSession();
              yield const AdvisorFailed(AdvisorFailure.tooManySteps);
              return;
            }
            // Out of tool rounds: answer with what you have.
            nudged = true;
            const nudge = 'Answer the farmer now, using the results above.';
            await _add(s, () => s.addUser(nudge), nudge);
            continue;
          }
          for (final call in calls.take(3)) {
            final tool = tools.where((t) => t.name == call.name).firstOrNull;
            yield StepStarted(call.name, call.args);
            ToolResult result;
            if (tool == null) {
              result = ToolResult.error('There is no tool called ${call.name}.');
            } else if (!seen.add(call.signature)) {
              result = const ToolResult.error('Already done: use the result you have and answer.');
            } else {
              try {
                result = await tool.run(call.args, context, turn);
              } catch (e) {
                result = ToolResult.error('The tool failed: $e');
              }
            }
            steps.add(call.name);
            sources.addAll(result.sources);
            if (result.card != null) cards.add(result.card!);
            final payload = result.payload;
            final json = jsonEncode(payload);
            outputs.add(json);
            yield StepDone(call.name, result);
            await _add(s, () => s.addToolResult(call.name, payload), json);
          }
      }
    }

    // A question about spraying always gets the rules' answer, even when the
    // model did not ask for it.
    var advice = _sprayAdvice(cards);
    String? appNote;
    if (advice == null && !steps.contains('get_spray_advice') && asksAboutSpraying(question)) {
      final tool = tools.where((t) => t.name == 'get_spray_advice').firstOrNull;
      if (tool != null) {
        yield StepStarted(tool.name, const {});
        ToolResult result;
        try {
          result = await tool.run(const {}, context, turn);
        } catch (e) {
          result = ToolResult.error('The tool failed: $e');
        }
        steps.add(tool.name);
        sources.addAll(result.sources);
        if (result.card != null) cards.add(result.card!);
        outputs.add(jsonEncode(result.payload));
        yield StepDone(tool.name, result);
        advice = _sprayAdvice(cards);
        final err = result.payload['error'];
        if (advice == null && err is String) appNote = err;
      }
    }

    var answer = cleanAnswer(text ?? '');
    try {
      if (advice != null) {
        // Claim-locked: the rules decide; the model only words it, checked.
        answer = await _lockedAnswer(s, advice, urdu: urdu, mixing: asksHowToMix(question));
      } else {
        if (appNote != null && answer.isEmpty) {
          final ask = 'The app says: $appNote Tell the farmer this in 1 or 2 short sentences, in English.';
          await _add(s, () => s.addUser(ask), ask);
          final r = await _generate(s);
          if (r is TextReply && r.text.trim().isNotEmpty) answer = cleanAnswer(r.text);
        }
        // Empty, or not English: ask once more, plainly.
        if (answer.isEmpty || !isMostlyEnglish(answer)) {
          final again = answer.isEmpty
              ? 'Please answer the farmer\'s question now in 2 to 4 short sentences, in English.'
              : 'Write that answer again in English only.';
          await _add(s, () => s.addUser(again), again);
          final retry = await _generate(s);
          final t = retry is TextReply ? cleanAnswer(retry.text) : '';
          if ((t.isNotEmpty && isMostlyEnglish(t)) || answer.isEmpty) answer = t;
        }
        if (urdu && answer.isNotEmpty) answer = await _toUrdu(s, answer, checked: outputs.join(' '));
      }
    } on _Stopped {
      yield const AdvisorFailed(AdvisorFailure.stopped);
      return;
    } on TimeoutException {
      await _dropSession();
      yield const AdvisorFailed(AdvisorFailure.timeout);
      return;
    } catch (_) {
      // Keep the answer so far.
    }
    if (answer.isEmpty) {
      yield const AdvisorFailed(AdvisorFailure.model, 'empty answer');
      return;
    }

    _history.add(Exchange(question.trim(), answer));
    yield AnswerReady(AdvisorAnswer(
      text: answer,
      sources: {for (final h in sources) h.id: h}.values.toList(),
      cards: cards,
      unverifiedAmounts: unverifiedAmounts(answer, outputs),
      steps: steps,
      tokensUsed: _used,
    ));
  }

  /// [urdu] in English, from a separate short conversation; null if that fails.
  /// The farm words Gemma mistranslates without help: on the phone it read
  /// "پیلی کنگی" (yellow rust) as something about ants.
  static const _translateSystem = 'Translate the farmer\'s message about their wheat crop from Urdu into simple '
      'English. Reply with the translation only. Words: کنگی = rust (the wheat disease); پیلی کنگی = yellow rust; '
      'بھوری کنگی = brown rust; سپرے = spray; دوا = medicine (fungicide); کھیت = field; فصل = crop; پتا / پتے = '
      'leaf / leaves; گندم = wheat; قسم / اقسام = variety / varieties (of wheat); بچی رہتی = resists; پانی لگانا = '
      'to irrigate; ملانا = to mix; بارش = rain; موسم = weather; موزوں = favourable; سٹہ = wheat ear.';

  Future<String?> _inEnglish(String urdu) async {
    AdvisorSession? t;
    try {
      t = await model.open(
          system: _translateSystem,
          tools: const []);
      await t.addUser(urdu.trim());
      final r = await t.generate().timeout(config.stepTimeout);
      final text = r is TextReply ? r.text.trim() : '';
      return text.isEmpty || !isMostlyEnglish(text) || text.length > 400 ? null : text;
    } catch (_) {
      return null;
    } finally {
      try {
        await t?.close();
      } catch (_) {}
    }
  }

  /// The rules' advice from this turn's spray or photo card, if any.
  RustAdvice? _sprayAdvice(List<AdvisorCard> cards) {
    for (final c in cards.reversed) {
      if (c is SprayCard) return c.advice;
      if (c is PhotoCard && c.advice != null) return c.advice;
    }
    return null;
  }

  /// The model words the rules' locked points; checked, one repair, then the
  /// plain template.
  Future<String> _lockedAnswer(AdvisorSession s, RustAdvice a, {required bool urdu, bool mixing = false}) async {
    final claims = sprayClaims(a, urdu: urdu);
    // "How do I mix it?": the rules' checked line on dose, water and safety
    // is one of the points, so the answer is not only "do not spray yet".
    final label = context.rules.notes['label'];
    if (mixing && label != null && !claims.any((c) => c.id == 'note_label')) {
      claims.add(LockedClaim('note_label', urdu && label.ur.isNotEmpty ? label.ur : label.en));
    }
    final names = productNames(context.rules);
    var ask = claimsPrompt(claims, urdu: urdu);
    for (var attempt = 0; attempt < 2; attempt++) {
      await _add(s, () => s.addUser(ask), ask);
      final r = await _generate(s);
      final t = r is TextReply ? cleanAnswer(r.text) : '';
      final problems =
          t.isEmpty ? const ['Write the answer.'] : checkClaims(t, claims, a, urdu: urdu, brandsAndActives: names);
      if (problems.isEmpty) return t;
      ask = 'Fix these problems and write it again: ${problems.join(' ')}';
    }
    return templateText(claims);
  }

  /// The English answer in Urdu: Urdu script, no number the English did not
  /// have, no tool names. Two tries; otherwise the English answer, which is better than a
  /// wrong Urdu one.
  Future<String> _toUrdu(AdvisorSession s, String english, {String checked = ''}) async {
    // Numbers the Urdu may carry: the English answer's, its number words
    // ("three days" becomes "3 دن"), and the tool results this turn.
    final allowed = {..._numbers(english), ..._numberWords(english), ..._numbers(checked)};
    var ask = 'Now write that answer for the farmer in Urdu script, with simple everyday words. Keep every number '
        'as digits and every product name in English letters, exactly. Add nothing.';
    for (var attempt = 0; attempt < 2; attempt++) {
      await _add(s, () => s.addUser(ask), ask);
      final r = await _generate(s);
      final t = r is TextReply ? cleanAnswer(r.text) : '';
      if (t.isNotEmpty && isMostlyUrdu(t) && _numbers(t).difference(allowed).isEmpty && !mentionsToolName(t)) {
        return t;
      }
      ask = 'Write it again in Urdu script only, with the same numbers and names, and nothing else.';
    }
    return english;
  }

  static const _words = {
    'one': '1', 'two': '2', 'three': '3', 'four': '4', 'five': '5', 'six': '6', 'seven': '7', 'eight': '8',
    'nine': '9', 'ten': '10', 'eleven': '11', 'twelve': '12', 'a week': '7', 'two weeks': '14',
  };

  static Set<String> _numberWords(String s) {
    final t = s.toLowerCase();
    return {
      for (final e in _words.entries)
        if (RegExp('\\b${e.key}\\b').hasMatch(t)) e.value,
    };
  }

  static Set<String> _numbers(String s) =>
      {for (final m in RegExp(r'\d+(?:\.\d+)?').allMatches(westernDigits(s))) m.group(0)!};

  /// The session to use: the current one if the system prompt is unchanged
  /// and there is room; otherwise a new one with recent exchanges replayed.
  Future<AdvisorSession> _sessionFor(String system, List<ToolSpec> specs) async {
    final current = _session;
    if (current != null && system == _sessionSystem && _used + config.reserveTokens <= config.contextTokens) {
      return current;
    }
    await _dropSession();
    final s = await model.open(system: system, tools: specs);
    _session = s;
    _sessionSystem = system;
    _used = await _count(s, system) + await _count(s, jsonEncode([for (final t in specs) t.parameters])) +
        specs.fold<int>(0, (n, t) => n + (t.description.length ~/ 4));

    // Newest exchanges first, as many as fit, replayed oldest first.
    final budget = (config.contextTokens * config.replayShare).floor();
    final keep = <(Exchange, int)>[];
    var total = 0;
    for (final e in _history.reversed) {
      final cost = await _count(s, e.question) + await _count(s, e.answer);
      if (total + cost > budget) break;
      total += cost;
      keep.insert(0, (e, cost));
    }
    for (final (e, cost) in keep) {
      await s.addUser(e.question);
      await s.addAssistant(e.answer);
      _used += cost;
    }
    return s;
  }

  Future<void> _add(AdvisorSession s, Future<void> Function() add, String text) async {
    await add();
    _used += await _count(s, text);
  }

  Future<int> _count(AdvisorSession s, String text) async {
    try {
      return await s.countTokens(text);
    } catch (_) {
      // Rough fallback: about 3 characters a token across Urdu and English.
      return (text.length / 3).ceil();
    }
  }

  Future<ModelReply> _generate(AdvisorSession s) async {
    final reply = await s.generate().timeout(config.stepTimeout, onTimeout: () async {
      await s.stop();
      throw TimeoutException('step');
    });
    if (_stopRequested) {
      // The native session may be mid-answer: start clean next time.
      await _dropSession();
      throw _Stopped();
    }
    if (reply is TextReply) _used += await _count(s, reply.text);
    return reply;
  }
}

class _Stopped implements Exception {}
