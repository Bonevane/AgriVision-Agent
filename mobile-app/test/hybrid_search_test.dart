import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/rag/hybrid_search.dart';
import 'package:wheat_agent_mobile/rag/rag_corpus_loader.dart';

/// The app's BM25 and fusion must rank exactly as the paper's Python benchmark
/// (paper/retrieval/bench.py), whose numbers justify using them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final fixture = (jsonDecode(File('test/fixtures/hybrid_parity.json').readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMessageHandler('flutter/assets',
        (message) async {
      final key = utf8.decode(message!.buffer.asUint8List());
      final f = File(Uri.decodeFull(key));
      return f.existsSync() ? ByteData.sublistView(f.readAsBytesSync()) : null;
    });
  });

  test('BM25 matches the Python benchmark on 20 Q&A questions', () async {
    final docs = await loadWheatRagCorpus();
    expect(docs.length, 204);
    final bm25 = Bm25Index({for (final d in docs) d.id: d.content});
    for (final f in fixture) {
      final s = bm25.scores(f['query'] as String);
      final pos = {for (var i = 0; i < docs.length; i++) docs[i].id: i};
      final top = (s.entries.where((e) => e.value > 0).toList()
            ..sort((a, b) {
              final c = b.value.compareTo(a.value);
              return c != 0 ? c : pos[a.key]!.compareTo(pos[b.key]!);
            }))
          .take(5)
          .map((e) => e.key)
          .toList();
      expect(top, f['bm25_top5'], reason: f['query'] as String);
      final want = (f['bm25_scores_top5'] as List).cast<num>();
      for (var i = 0; i < top.length; i++) {
        expect(s[top[i]], closeTo(want[i].toDouble(), 1e-6));
      }
    }
  });

  test('fusion gives the benchmark hybrid order from the same scores', () async {
    final docs = await loadWheatRagCorpus();
    final bm25 = Bm25Index({for (final d in docs) d.id: d.content});
    for (final f in fixture) {
      final dense = (f['dense'] as Map).map((k, v) => MapEntry(k as String, (v as num).toDouble()));
      final order = fuseScores(dense, bm25.scores(f['query'] as String));
      expect(order.take(5).toList(), f['hybrid_top5'], reason: f['query'] as String);
    }
  });

  test('fusion with no keyword matches keeps the dense order', () {
    expect(fuseScores({'a': 0.9, 'b': 0.5, 'c': 0.7}, const {}), ['a', 'c', 'b']);
  });

  test('farmers\' rust names get the guide\'s names', () {
    expect(withGuideTerms('How does yellow rust spread?'),
        'How does yellow rust spread? (stripe rust) (spore dispersal, wind)');
    expect(withGuideTerms('What does brown rust look like on the leaf?'),
        'What does brown rust look like on the leaf? (leaf rust)');
    expect(withGuideTerms('stripe rust symptoms'), 'stripe rust symptoms');
    expect(withGuideTerms('When should I irrigate?'), 'When should I irrigate?');
  });

  test('a brown rust question gets the passage about leaf rust first', () {
    final hits = [
      ('a', 'Field identification procedure', 'stripe rust pustules in rows'),
      ('b', 'Scoring', 'stripe rust; leaf rust is scored the same way'),
      ('c', 'Telling stripe rust apart from leaf rust', 'leaf rust is round and scattered'),
    ];
    List<String> ids(String q) => [for (final h in preferNamedRust(q, hits, (h) => h.$2, (h) => h.$3)) h.$1];
    expect(ids('brown rust symptoms (leaf rust)'), ['c', 'b', 'a']);
    expect(ids('yellow rust symptoms (stripe rust)'), ['a', 'b', 'c']);
    expect(ids('leaf rust or stem rust?'), ['a', 'b', 'c']);
  });
}
