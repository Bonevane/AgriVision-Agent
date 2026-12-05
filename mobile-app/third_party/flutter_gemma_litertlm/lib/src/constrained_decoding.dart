/// AgriVision patch (see ../../PATCH.md): whether conversations with tools use
/// LiteRT-LM's constrained decoding for tool calls. Its Fst-Constraints
/// library only accepts Gemma's stock 262,144-token vocabulary, so a
/// vocabulary-trimmed .litertlm fails to open a conversation with tools
/// ("Unsupported vocabulary type for Fst-Constraints library") unless this is
/// false. Set before creating chats.
bool liteRtLmConstrainedDecoding = true;

/// AgriVision patch (see ../../PATCH.md): LiteRT-LM engine settings that
/// change memory use, which the plugin does not expose. Null keeps the
/// runtime's default. Set before the model is loaded.
class LiteRtLmTuning {
  /// Prompt tokens read per prefill step on CPU; smaller chunks need smaller
  /// activation buffers.
  static int? prefillChunkSize;

  /// 0 F32, 1 F16, 2 I16, 3 I8 (LiteRT-LM's ActivationDataType).
  static int? activationDataType;

  /// Load the file's sections in parallel (runtime default: true).
  static bool? parallelFileSectionLoading;

  /// Forces multi-token-prediction drafting on or off.
  static bool? speculativeDecoding;
}
