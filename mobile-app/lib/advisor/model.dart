import 'dart:convert';

import 'package:flutter_gemma/flutter_gemma.dart' as fg;

import '../llm/gemma_runtime.dart';

/// The language model behind the Advisor, reduced to what the Advisor loop
/// needs. [GemmaModel] runs Gemma 4 on the phone; tests use a scripted model,
/// so the whole loop (tools, budget, guards) is tested without the 2.6 GB model.
abstract class AdvisorModel {
  /// A fresh conversation with this system prompt and these tools.
  Future<AdvisorSession> open({required String system, required List<ToolSpec> tools});
}

/// One conversation's state inside the model (its KV cache).
abstract class AdvisorSession {
  Future<void> addUser(String text);

  /// A past answer, replayed after the conversation was compacted.
  Future<void> addAssistant(String text);

  /// The result of a tool the model asked for, as compact JSON.
  Future<void> addToolResult(String tool, Map<String, Object?> result);

  /// The model's next step: a final answer or tool calls.
  Future<ModelReply> generate();

  /// Tokens [text] takes in this model's vocabulary.
  Future<int> countTokens(String text);

  Future<void> stop();
  Future<void> close();
}

/// A tool as the model sees it: name, what it is for, JSON-schema parameters.
class ToolSpec {
  final String name;
  final String description;
  final Map<String, Object?> parameters;
  const ToolSpec(this.name, this.description, [this.parameters = const {'type': 'object', 'properties': {}}]);
}

sealed class ModelReply {
  const ModelReply();
}

class TextReply extends ModelReply {
  final String text;
  const TextReply(this.text);
}

class ToolCallsReply extends ModelReply {
  final List<ToolCall> calls;
  const ToolCallsReply(this.calls);
}

class ToolCall {
  final String name;
  final Map<String, Object?> args;
  const ToolCall(this.name, [this.args = const {}]);

  /// Same tool with the same arguments (used to stop the model looping).
  String get signature => '$name ${jsonEncode(args)}';

  @override
  String toString() => signature;
}

/// Gemma 4 E2B through flutter_gemma (LiteRT-LM), with native tool calling.
class GemmaModel implements AdvisorModel {
  /// The whole conversation, prompt and answer, in tokens. The checkpoint
  /// supports far more; this keeps the KV cache to a size mid-range phones hold.
  final int contextTokens;

  /// Longest answer or tool call the model may write in one step.
  final int maxOutputTokens;

  const GemmaModel({this.contextTokens = gemmaContextTokens, this.maxOutputTokens = 512});

  @override
  Future<AdvisorSession> open({required String system, required List<ToolSpec> tools}) async {
    final model = await fg.FlutterGemma.getActiveModel(maxTokens: contextTokens, preferredBackend: gemmaBackend);
    final chat = await model.createChat(
      // Greedy decoding: the same question gets the same answer, which the
      // evaluation runs depend on.
      temperature: 0,
      topK: 1,
      // The Advisor manages the context itself (see AdvisorMemory); keep
      // flutter_gemma's own trimming out of the way.
      tokenBuffer: 64,
      supportsFunctionCalls: tools.isNotEmpty,
      // gemma4, not gemmaIt: the native SDK tool-calling path (see GemmaService).
      modelType: fg.ModelType.gemma4,
      toolChoice: tools.isEmpty ? fg.ToolChoice.none : fg.ToolChoice.auto,
      tools: [for (final t in tools) fg.Tool(name: t.name, description: t.description, parameters: t.parameters)],
      systemInstruction: system,
      maxOutputTokens: maxOutputTokens,
    );
    return _GemmaSession(chat);
  }
}

class _GemmaSession implements AdvisorSession {
  final fg.InferenceChat _chat;
  _GemmaSession(this._chat);

  @override
  Future<void> addUser(String text) => _chat.addQuery(fg.Message.text(text: text, isUser: true));

  @override
  Future<void> addAssistant(String text) => _chat.addQuery(fg.Message.text(text: text, isUser: false));

  @override
  Future<void> addToolResult(String tool, Map<String, Object?> result) =>
      _chat.addQuery(fg.Message.toolResponse(toolName: tool, response: result));

  @override
  Future<ModelReply> generate() async {
    final r = await _chat.generateChatResponse();
    return switch (r) {
      fg.FunctionCallResponse(:final name, :final args) => ToolCallsReply([ToolCall(name, args)]),
      fg.ParallelFunctionCallResponse(:final calls) =>
        ToolCallsReply([for (final c in calls) ToolCall(c.name, c.args)]),
      fg.TextResponse(:final token) => TextReply(token),
      _ => const TextReply(''),
    };
  }

  @override
  Future<int> countTokens(String text) => _chat.session.sizeInTokens(text);

  @override
  Future<void> stop() => _chat.stopGeneration();

  @override
  Future<void> close() => _chat.close();
}
