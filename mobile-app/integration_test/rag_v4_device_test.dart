import 'package:flutter/foundation.dart';

import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_gemma_rag_qdrant/flutter_gemma_rag_qdrant.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:wheat_agent_mobile/rag/minilm_embedder.dart';
import 'package:wheat_agent_mobile/rag/rag_corpus_loader.dart';
import 'package:wheat_agent_mobile/rag/wheat_rag_service.dart';

/// On-device verification of the rag_v4 pipeline.
///
/// Runs the real embedder, the real corpus and the real vector store on the
/// attached handset -- `flutter analyze` passing says nothing about whether an
/// int8 ONNX model loads on arm64 or how long indexing 200 documents takes.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await FlutterGemma.initialize(vectorStore: QdrantVectorStore());
  });

  test('corpus loads with the expected shape', () async {
    final sw = Stopwatch()..start();
    final docs = await loadWheatRagCorpus();
    sw.stop();
    final ids = docs.map((d) => d.id).toSet();
    final tagged = <String, int>{};
    for (final d in docs) {
      final t = d.metadata['transfers_to_pakistan'] ?? '';
      tagged[t] = (tagged[t] ?? 0) + 1;
    }
    debugPrint('RAGTEST corpus_load_ms=${sw.elapsedMilliseconds}');
    debugPrint('RAGTEST docs=${docs.length} unique_ids=${ids.length}');
    debugPrint('RAGTEST transfers=$tagged');
    expect(docs.length, greaterThan(190));
    expect(ids.length, docs.length, reason: 'duplicate document ids');
    expect(docs.every((d) => d.content.trim().isNotEmpty), isTrue);
  });

  test('embedder loads and produces normalised 384-d vectors', () async {
    final e = MiniLmEmbedder();
    final swLoad = Stopwatch()..start();
    await e.load();
    swLoad.stop();
    debugPrint('RAGTEST embedder_load_ms=${swLoad.elapsedMilliseconds}');

    final sw = Stopwatch()..start();
    final v = await e.embedBatch([
      'What do I spray for yellow rust?',
      'How much water per acre?',
    ]);
    sw.stop();
    debugPrint('RAGTEST embed_2_ms=${sw.elapsedMilliseconds}');

    expect(v.length, 2);
    expect(v.first.length, MiniLmEmbedder.dimension);
    var norm = 0.0;
    for (final x in v.first) {
      norm += x * x;
    }
    debugPrint('RAGTEST l2_norm=${norm.toStringAsFixed(4)}');
    expect(norm, closeTo(1.0, 0.01), reason: 'vectors must be L2-normalised');

    // Related queries should score above unrelated ones.
    double dot(List<double> a, List<double> b) {
      var s = 0.0;
      for (var i = 0; i < a.length; i++) {
        s += a[i] * b[i];
      }
      return s;
    }

    final probe = await e.embedBatch([
      'yellow rust fungicide spray',
      'wheat stripe rust treatment',
      'how to bake sourdough bread',
    ]);
    final near = dot(probe[0], probe[1]);
    final far = dot(probe[0], probe[2]);
    debugPrint('RAGTEST sim_related=${near.toStringAsFixed(3)} '
        'sim_unrelated=${far.toStringAsFixed(3)}');
    expect(near, greaterThan(far),
        reason: 'related text must score above unrelated');
    await e.close();
  });

  test('full index build, then retrieval with the region gate', timeout: const Timeout(Duration(minutes: 15)), () async {
    final rag = WheatRagService();
    final sw = Stopwatch()..start();
    await rag.ensureReady(onLog: (m) => debugPrint('RAGTEST log: $m'));
    sw.stop();
    debugPrint('RAGTEST index_total_ms=${sw.elapsedMilliseconds}');
    expect(rag.isReady, isTrue);

    for (final query in [
      'How much water should I mix per acre for a rust spray?',
      'Which variety should I plant in Pakistan for rust resistance?',
      'What protective equipment do I need?',
    ]) {
      final q = Stopwatch()..start();
      final ctx = await rag.retrieveContext(query,
          onLog: (m) => debugPrint('RAGTEST log: $m'));
      q.stop();
      debugPrint('RAGTEST query_ms=${q.elapsedMilliseconds} '
          'chars=${ctx.length} q="$query"');
      debugPrint('RAGTEST ctx_head=${ctx.replaceAll("\n", " ")
          .substring(0, ctx.length < 220 ? ctx.length : 220)}');
      expect(ctx, isNotEmpty);
    }
    await rag.close();

    // Warm start: a fresh service over the SAME on-disk index must skip
    // re-embedding entirely, thanks to the corpus fingerprint.
    final sw2 = Stopwatch()..start();
    final rag2 = WheatRagService();
    var reindexed = false;
    await rag2.ensureReady(onLog: (m) {
      debugPrint('RAGTEST warm: $m');
      if (m.startsWith('Indexing')) reindexed = true;
    });
    sw2.stop();
    debugPrint('RAGTEST warm_start_ms=${sw2.elapsedMilliseconds} '
        'reindexed=$reindexed');
    expect(reindexed, isFalse,
        reason: 'fingerprint check should have skipped re-indexing');
    await rag2.close();
  });
}
