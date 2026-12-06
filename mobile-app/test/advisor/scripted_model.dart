import 'dart:async';

import 'package:wheat_agent_mobile/advisor/model.dart';

/// A model that plays back a script, for testing the Advisor loop without
/// Gemma. [reply] decides each step from what the session has seen so far.
class ScriptedModel implements AdvisorModel {
  final FutureOr<ModelReply> Function(ScriptedSession s) reply;
  final sessions = <ScriptedSession>[];

  ScriptedModel(this.reply);

  /// Plays [replies] in order across all sessions.
  factory ScriptedModel.sequence(List<ModelReply> replies) {
    var i = 0;
    return ScriptedModel((_) => i < replies.length ? replies[i++] : const TextReply('(script ran out)'));
  }

  ScriptedSession get last => sessions.last;

  /// The Advisor's side conversations that put an Urdu question into English.
  /// They answer [translation] and stay out of [sessions] and the script.
  final translations = <ScriptedSession>[];
  String translation = 'The question in English.';

  /// Side conversations that write an English answer in Urdu script (the last
  /// try of Advisor._toUrdu). They take their reply from the script but stay
  /// out of [sessions].
  final urduSides = <ScriptedSession>[];

  @override
  Future<AdvisorSession> open({required String system, required List<ToolSpec> tools}) async {
    final s = ScriptedSession(this, system, tools);
    (system.startsWith('Translate')
            ? translations
            : system.startsWith('Write the farmer')
                ? urduSides
                : sessions)
        .add(s);
    return s;
  }
}

class ScriptedSession implements AdvisorSession {
  final ScriptedModel model;
  final String system;
  final List<ToolSpec> tools;

  /// Everything added, as (kind, text): kind is user, assistant, model or tool:NAME.
  final log = <(String, String)>[];
  bool closed = false;
  int stops = 0;

  ScriptedSession(this.model, this.system, this.tools);

  List<String> get users => [for (final (k, t) in log) if (k == 'user') t];
  List<(String, String)> get toolResults => [for (final (k, t) in log) if (k.startsWith('tool:')) (k.substring(5), t)];

  @override
  Future<void> addUser(String text) async => log.add(('user', text));

  @override
  Future<void> addAssistant(String text) async => log.add(('assistant', text));

  @override
  Future<void> addToolResult(String tool, Map<String, Object?> result) async => log.add(('tool:$tool', '$result'));

  @override
  Future<ModelReply> generate() async {
    final r = system.startsWith('Translate') ? TextReply(model.translation) : await model.reply(this);
    if (r is TextReply) log.add(('model', r.text));
    if (r is ToolCallsReply) log.add(('model', 'calls ${r.calls}'));
    return r;
  }

  @override
  Future<int> countTokens(String text) async => (text.length / 4).ceil();

  @override
  Future<void> stop() async => stops++;

  @override
  Future<void> close() async => closed = true;
}
