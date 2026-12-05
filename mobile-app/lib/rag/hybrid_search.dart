import 'dart:math';

/// Farmers' names for the rusts next to the guide's: the knowledge base says
/// "stripe rust" and "leaf rust", farmers say "yellow rust" and "brown rust",
/// and "how does it spread" found symptom passages instead of the one on spore
/// dispersal. Applied to the query before both the embedding and BM25.
String withGuideTerms(String query) {
  var q = query;
  for (final (from, add) in _guideTerms) {
    if (from.hasMatch(q) && !q.toLowerCase().contains(add)) q = '$q ($add)';
  }
  return q;
}

/// When [query] names leaf (brown) or stem (black) rust, the hits about it
/// first: the guide is mostly about stripe rust, and a brown rust question got
/// three stripe rust passages, which Gemma then described as brown rust. Topic
/// match first, then text, otherwise the search order.
List<T> preferNamedRust<T>(String query, List<T> hits, String Function(T) topic, String Function(T) text) {
  final q = query.toLowerCase();
  final named = [for (final d in const ['leaf rust', 'stem rust']) if (q.contains(d)) d];
  if (named.length != 1) return hits;
  final d = named.single;
  int rank(T h) => topic(h).toLowerCase().contains(d) ? 0 : text(h).toLowerCase().contains(d) ? 1 : 2;
  final indexed = [for (var i = 0; i < hits.length; i++) (i, hits[i])];
  indexed.sort((a, b) => rank(a.$2) != rank(b.$2) ? rank(a.$2) - rank(b.$2) : a.$1 - b.$1);
  return [for (final (_, h) in indexed) h];
}

final _guideTerms = <(RegExp, String)>[
  (RegExp(r'\byellow rust\b', caseSensitive: false), 'stripe rust'),
  (RegExp(r'\bbrown rust\b', caseSensitive: false), 'leaf rust'),
  (RegExp(r'\bblack rust\b', caseSensitive: false), 'stem rust'),
  (RegExp(r'\bspread(s|ing)?\b', caseSensitive: false), 'spore dispersal, wind'),
];

/// Okapi BM25 over the knowledge base, and its fusion with MiniLM scores.
///
/// The paper's retrieval benchmark (paper/retrieval/bench.py, 146 Q&A pairs)
/// found the 50/50 min-max hybrid finds more of the right rows than MiniLM
/// alone: recall@3 0.712 vs 0.627 with the Pakistan filter (p = 0.016). Exact
/// words matter most for product names, doses and out-of-scope questions,
/// where dense retrieval was weakest. Tokenisation and constants mirror the
/// Python benchmark, checked by test/hybrid_search_test.dart.
class Bm25Index {
  static final _token = RegExp(r'[a-z0-9]+(?:[.%][a-z0-9]+)?');
  static const _stop = {
    'a', 'an', 'the', 'of', 'to', 'in', 'for', 'on', 'at', 'is', 'are', 'was', 'were', 'be', 'been', 'and', 'or',
    'if', 'it', 'its', 'this', 'that', 'with', 'by', 'from', 'as', 'what', 'which', 'how', 'when', 'who', 'does',
    'do', 'can', 'i', 'my', 'me', 'we', 'our', 'should', 'would', 'could', 'will', 'there', 'their', 'than',
    'then', 'into', 'about', 'any', 'some', 'much', 'many',
  };

  final double k1;
  final double b;
  final List<String> ids;
  final List<Map<String, int>> _tf;
  final List<int> _len;
  final Map<String, double> _idf;
  final double _avgLen;

  Bm25Index._(this.ids, this._tf, this._len, this._idf, this._avgLen, this.k1, this.b);

  factory Bm25Index(Map<String, String> docs, {double k1 = 1.5, double b = 0.75}) {
    final ids = docs.keys.toList();
    final tf = <Map<String, int>>[];
    final df = <String, int>{};
    for (final id in ids) {
      final counts = <String, int>{};
      for (final t in tokens(docs[id]!)) {
        counts[t] = (counts[t] ?? 0) + 1;
      }
      tf.add(counts);
      for (final t in counts.keys) {
        df[t] = (df[t] ?? 0) + 1;
      }
    }
    final len = [for (final c in tf) c.values.fold<int>(0, (a, v) => a + v)];
    final n = ids.length;
    final idf = {for (final e in df.entries) e.key: log(1 + (n - e.value + 0.5) / (e.value + 0.5))};
    final avg = n == 0 ? 0.0 : len.reduce((a, v) => a + v) / n;
    return Bm25Index._(ids, tf, len, idf, avg, k1, b);
  }

  static List<String> tokens(String s) =>
      _token.allMatches(s.toLowerCase()).map((m) => m.group(0)!).where((t) => !_stop.contains(t)).toList();

  /// BM25 score of every document for [query].
  Map<String, double> scores(String query) {
    final out = {for (final id in ids) id: 0.0};
    for (final w in tokens(query).toSet()) {
      final idf = _idf[w];
      if (idf == null) continue;
      for (var i = 0; i < ids.length; i++) {
        final f = _tf[i][w];
        if (f == null) continue;
        out[ids[i]] = out[ids[i]]! + idf * f * (k1 + 1) / (f + k1 * (1 - b + b * _len[i] / _avgLen));
      }
    }
    return out;
  }
}

/// Min-max normalises [dense] and [sparse] over the documents in [dense] (the
/// ones that passed the region filter), fuses them as alpha*dense +
/// (1-alpha)*sparse, and returns ids best first. Ties keep [dense]'s order.
List<String> fuseScores(Map<String, double> dense, Map<String, double> sparse, {double alpha = 0.5}) {
  final ids = dense.keys.toList();
  if (ids.isEmpty) return const [];
  Map<String, double> norm(Map<String, double> m) {
    final v = [for (final id in ids) m[id] ?? 0.0];
    final lo = v.reduce(min), hi = v.reduce(max);
    return {for (final id in ids) id: hi > lo ? ((m[id] ?? 0.0) - lo) / (hi - lo) : 0.0};
  }

  final d = norm(dense), s = norm(sparse);
  final order = List<int>.generate(ids.length, (i) => i);
  final fused = [for (final id in ids) alpha * d[id]! + (1 - alpha) * s[id]!];
  order.sort((a, c) {
    final cmp = fused[c].compareTo(fused[a]);
    return cmp != 0 ? cmp : a.compareTo(c);
  });
  return [for (final i in order) ids[i]];
}
