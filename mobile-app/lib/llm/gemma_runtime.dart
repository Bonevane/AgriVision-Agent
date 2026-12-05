import 'package:flutter_gemma/flutter_gemma.dart' as fg;

// How Gemma runs on the phone, set at build time so the app, the Advisor
// evaluation and the benchmark agree:
//
//   --dart-define=GEMMA_BACKEND=cpu|gpu   --dart-define=GEMMA_CONTEXT=2048|3072|4096
//
// Memory on a Pixel 9 Pro (gemma-shrink/README.md): the GPU backend copies the
// weights into about 1.9 GB of graphics memory, so the app peaks near 2.9 GB;
// on CPU it peaks near 1.9 GB (2,048 tokens) to 2.2 GB (4,096). CPU reads a
// long prompt about 5x slower.

/// 'cpu' or 'gpu'.
const gemmaBackendName = String.fromEnvironment('GEMMA_BACKEND', defaultValue: 'gpu');

/// The whole conversation, prompt and answer, in tokens (the KV cache size).
const gemmaContextTokens = int.fromEnvironment('GEMMA_CONTEXT', defaultValue: 4096);

fg.PreferredBackend get gemmaBackend => gemmaBackendName == 'cpu' ? fg.PreferredBackend.cpu : fg.PreferredBackend.gpu;

/// Room the Advisor keeps free for one more question (system prompt aside, one
/// question with tools took up to about 810 tokens in the phone evaluation).
const advisorReserveTokens = gemmaContextTokens >= 4096
    ? 1700
    : gemmaContextTokens >= 3072
        ? 1300
        : 1000;

/// Share of the context replayed earlier exchanges may take after compaction.
const advisorReplayShare = gemmaContextTokens >= 4096
    ? 0.3
    : gemmaContextTokens >= 3072
        ? 0.25
        : 0.15;
