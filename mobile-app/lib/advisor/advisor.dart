import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'guards.dart';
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
    this.contextTokens = 4096,
    this.reserveTokens = 1700,
    this.replayShare = 0.3,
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
    try {
      final system = advisorSystemPrompt(
        urdu: urdu,
        farm: farmSummary(field: await context.field(), rules: context.rules, now: context.now()),
        now: context.now(),
        tools: specs,
      );
      s = await _sessionFor(system, specs);
      final prompt = [
        if (extra != null && extra.trim().isNotEmpty) extra.trim(),
        if (photo != null) 'A leaf photo is attached.',
        question.trim(),
        urdu ? '(Answer in Urdu script.)' : '(Answer in English.)',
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

      switch (reply) {
        case TextReply(text: final t):
          // "I need to check the weather first" with no call: once, ask for the call.
          if (!announcedNudge && step < config.maxSteps && announcesToolUse(t)) {
            announcedNudge = true;
            const nudge = 'Do not say you will check: call the tool now, then answer the farmer.';
            await _add(s, () => s.addUser(nudge), nudge);
            continue;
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

    var answer = cleanAnswer(text ?? '');
    try {
      // Empty, or in the wrong language: ask once more, plainly.
      final wrongLanguage = answer.isNotEmpty && (urdu ? !isMostlyUrdu(answer) : !isMostlyEnglish(answer));
      if (answer.isEmpty || wrongLanguage) {
        final again = answer.isEmpty
            ? 'Please answer the farmer\'s question now in 2 to 4 short sentences.'
            : (urdu ? 'Write that answer again in Urdu script only.' : 'Write that answer again in English only.');
        await _add(s, () => s.addUser(again), again);
        final retry = await _generate(s);
        final t = retry is TextReply ? cleanAnswer(retry.text) : '';
        final better = t.isNotEmpty && (urdu ? isMostlyUrdu(t) : isMostlyEnglish(t));
        if (better || answer.isEmpty) answer = t;
      }
    } on _Stopped {
      yield const AdvisorFailed(AdvisorFailure.stopped);
      return;
    } on TimeoutException {
      await _dropSession();
      yield const AdvisorFailed(AdvisorFailure.timeout);
      return;
    } catch (_) {
      // Keep the first answer.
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
