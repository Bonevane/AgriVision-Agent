import 'dart:io';

import 'package:flutter_gemma/flutter_gemma.dart' as fg;

// How Gemma runs on the phone, set at build time so the app, the Advisor
// evaluation and the benchmark agree:
//
//   --dart-define=GEMMA_BACKEND=auto|cpu|gpu   --dart-define=GEMMA_CONTEXT=3072|4096
//
// Memory on a Pixel 9 Pro (gemma-shrink/README.md): the GPU backend copies the
// weights into about 1.9 GB of graphics memory: the app peaked at 3.39 GB in the
// Advisor evaluation, against 2.76 GB on CPU with a 3,072-token context. CPU reads a
// long prompt about 5x slower, and in the Advisor evaluation answered about
// 3x slower (27 s median against 8 s) and passed 15 of 20 scenarios against
// 20 of 20. A 2,048-token context crashed LiteRT-LM mid-conversation.
//
// 'auto' (the default) uses the GPU on phones with 8 GB of RAM or more and the
// CPU below that, where a 3.4 GB peak would get the app killed.

/// 'auto', 'cpu' or 'gpu', as built.
const gemmaBackendSetting = String.fromEnvironment('GEMMA_BACKEND', defaultValue: 'auto');

/// Phones with at least this much RAM run Gemma on the GPU under 'auto'.
const _gpuMinRamKb = 7500 * 1024;

/// 'cpu' or 'gpu': [gemmaBackendSetting] with 'auto' resolved for this phone.
final String gemmaBackendName = gemmaBackendSetting != 'auto' ? gemmaBackendSetting : _autoBackend();

String _autoBackend() {
  try {
    final m = RegExp(r'MemTotal:\s+(\d+) kB').firstMatch(File('/proc/meminfo').readAsStringSync());
    if (m != null && int.parse(m.group(1)!) < _gpuMinRamKb) return 'cpu';
  } catch (_) {}
  return 'gpu';
}

/// The whole conversation, prompt and answer, in tokens (the KV cache size).
/// 4,096 on both backends: on CPU each 1,024 tokens less saved about 0.12 GB
/// in the benchmark, and 2,048 crashed the runtime in a long conversation.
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
