// Gemma on the phone: load time, time to first token, decode speed and peak
// memory, for whichever .litertlm the build points at. Used to compare
// Google's checkpoint with the trimmed ones from gemma-shrink/.
//
//   tool/gemma_bench.sh [model.litertlm ...]     (Android phone connected)
//
// Prints GEMMABENCH lines (JSON). Greedy decoding, so two files that hold the
// same model give the same text.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_gemma_litertlm/flutter_gemma_litertlm.dart';
import 'package:flutter_gemma_rag_qdrant/flutter_gemma_rag_qdrant.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wheat_agent_mobile/llm/gemma_service.dart';

const _backend = String.fromEnvironment('GEMMA_BACKEND', defaultValue: 'cpu');

const _paragraph = 'Stripe rust of wheat is caused by a fungus that spreads in cool, damp weather. '
    'Yellow stripes of powdery spores form between the leaf veins, and a susceptible variety can lose much of '
    'its yield if the disease reaches the flag leaf before flowering. Farmers should scout the field twice a '
    'week from January, look at the upper leaves, and follow the advice of the agriculture department on '
    'resistant varieties and fungicide timing. ';

final _prompts = <(String, String)>[
  ('en_short', 'My wheat leaves have yellow stripes of powder. What is it and what should I do? Answer in two sentences.'),
  ('ur_short', 'گندم کے پتوں پر پیلی دھاریاں ہیں۔ کیا کروں؟ دو جملوں میں جواب دیں۔'),
  ('en_long_prefill', '${List.filled(14, _paragraph).join()}\n\nIn two sentences, what should the farmer do this week?'),
];

Map<String, int> _memKb() {
  final out = <String, int>{};
  for (final l in File('/proc/self/status').readAsLinesSync()) {
    final m = RegExp(r'^(VmRSS|VmHWM):\s+(\d+) kB').firstMatch(l);
    if (m != null) out[m.group(1)!] = int.parse(m.group(2)!);
  }
  return out;
}

void _emit(Map<String, Object?> j) => debugPrint('GEMMABENCH ${jsonEncode(j)}');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Gemma benchmark', (tester) async {
    await FlutterGemma.initialize(inferenceEngines: const [LiteRtLmEngine()], vectorStore: QdrantVectorStore());
    // Creates the app's external files folder (owned by the app) on a fresh
    // install, so models pushed there with adb afterwards are readable.
    final ext = await getExternalStorageDirectory();
    final path = GemmaService.overridePath;
    final gemma = GemmaService();
    if (!await gemma.isModelDownloaded()) {
      _emit({'error': 'model not on the phone', 'path': path, 'app_folder': ext?.path});
      markTestSkipped('model not on the phone');
      return;
    }
    final file = path.isEmpty ? 'downloaded checkpoint' : path.split('/').last;
    final size = path.isEmpty ? null : await File(path).length();
    final backend = _backend == 'gpu' ? PreferredBackend.gpu : PreferredBackend.cpu;
    _emit({'phase': 'start', 'file': file, 'bytes': size, 'backend': _backend, 'mem_kb': _memKb()});

    final sw = Stopwatch()..start();
    await gemma.ensureModelInstalled();
    final installMs = sw.elapsedMilliseconds;
    sw.reset();
    final model = await FlutterGemma.getActiveModel(maxTokens: 4096, preferredBackend: backend);
    final loadMs = sw.elapsedMilliseconds;
    _emit({'phase': 'loaded', 'file': file, 'install_ms': installMs, 'load_ms': loadMs, 'mem_kb': _memKb()});

    for (final (id, prompt) in _prompts) {
      sw.reset();
      final chat = await model.createChat(temperature: 0, topK: 1, maxOutputTokens: 160, modelType: ModelType.gemma4);
      final chatMs = sw.elapsedMilliseconds;
      final promptTokens = await chat.session.sizeInTokens(prompt);
      await chat.addQueryChunk(Message.text(text: prompt, isUser: true));
      sw.reset();
      int? firstMs;
      final text = StringBuffer();
      await for (final r in chat.generateChatResponseAsync()) {
        if (r is TextResponse) {
          firstMs ??= sw.elapsedMilliseconds;
          text.write(r.token);
        }
      }
      final totalMs = sw.elapsedMilliseconds;
      final outTokens = await chat.session.sizeInTokens(text.toString());
      final decodeS = (totalMs - (firstMs ?? totalMs)) / 1000;
      _emit({
        'phase': 'prompt',
        'file': file,
        'backend': _backend,
        'id': id,
        'create_chat_ms': chatMs,
        'prompt_tokens': promptTokens,
        'ttft_ms': firstMs,
        'total_ms': totalMs,
        'out_tokens': outTokens,
        'decode_tok_s': decodeS > 0 ? double.parse(((outTokens - 1) / decodeS).toStringAsFixed(1)) : null,
        'prefill_tok_s': firstMs != null && firstMs > 0 ? double.parse((promptTokens / (firstMs / 1000)).toStringAsFixed(1)) : null,
        'mem_kb': _memKb(),
        'text': text.toString(),
      });
      await chat.close();
    }
    await model.close();
    _emit({'phase': 'done', 'file': file, 'mem_kb': _memKb()});
  }, timeout: const Timeout(Duration(minutes: 30)));
}
