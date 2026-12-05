# Vendored flutter_gemma_litertlm 1.0.2 (MIT, see LICENSE)

Copied from pub.dev with one change, so the app can run vocabulary-trimmed Gemma
files (gemma-shrink/) with tools:

- `lib/src/constrained_decoding.dart`: a global `liteRtLmConstrainedDecoding`
  (default true, the upstream behaviour), exported from the package.
- `lib/src/ffi/litert_lm_client.dart`: `litert_lm_conversation_config_create`
  gets `toolsJson != null && liteRtLmConstrainedDecoding` instead of
  `toolsJson != null`.

Why: LiteRT-LM's constrained decoding for tool calls (prebuilt
libGemmaModelConstraintProvider) rejects any vocabulary but Gemma's stock one
("Unsupported vocabulary type for Fst-Constraints library"), and upstream turns
it on whenever tools are passed. Constrained decoding is optional in LiteRT-LM
(ConversationConfig::SetEnableConstrainedDecoding).

Also removed: `resolution: workspace` in pubspec.yaml (it is a path package
here) and the package's tests.

## Memory settings (LiteRtLmTuning)

`lib/src/constrained_decoding.dart` adds `LiteRtLmTuning` (prefill chunk size, activation
type, parallel section loading, speculative decoding); `litert_lm_client.dart` passes any that
are set to the engine settings through the existing C API. Unset keeps the runtime default.
