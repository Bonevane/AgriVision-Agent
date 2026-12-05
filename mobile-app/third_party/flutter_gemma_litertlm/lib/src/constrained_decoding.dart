/// AgriVision patch (see ../../PATCH.md): whether conversations with tools use
/// LiteRT-LM's constrained decoding for tool calls. Its Fst-Constraints
/// library only accepts Gemma's stock 262,144-token vocabulary, so a
/// vocabulary-trimmed .litertlm fails to open a conversation with tools
/// ("Unsupported vocabulary type for Fst-Constraints library") unless this is
/// false. Set before creating chats.
bool liteRtLmConstrainedDecoding = true;
