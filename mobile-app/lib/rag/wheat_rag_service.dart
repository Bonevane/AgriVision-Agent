import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:flutter_gemma_rag_qdrant/flutter_gemma_rag_qdrant.dart';
import 'package:path_provider/path_provider.dart';

import 'hybrid_search.dart';
import 'minilm_embedder.dart';
import 'rag_corpus_loader.dart';
import 'selective_content_reduction.dart';

/// On-device RAG over the rag_v4 wheat knowledge base (202 rows).
///
/// Embeddings come from MiniLM on onnxruntime rather than flutter_gemma's
/// embedding backend: that backend is SentencePiece-only with Gemma's special
/// token ids hardcoded, so a WordPiece model cannot load through it. Storage
/// still uses qdrant-edge, driven directly through [VectorStoreRepository]
/// (whose searchSimilar takes a query VECTOR), which keeps payload filtering --
/// the mechanism enforcing the Pakistan region gate.
///
/// Brute force is fine here: qdrant-edge auto-selects it below ~20k points, and
/// the corpus is 200.
class WheatRagService {
  static const _dbDirName = 'wheat_rag_qdrant_v4';
  static const _fingerprintFile = 'corpus_v4.fingerprint';

  final MiniLmEmbedder _embedder = MiniLmEmbedder();
  QdrantVectorStore? _store;

  /// Keyword index over the same rows, for hybrid retrieval (see hybrid_search.dart).
  Bm25Index? _bm25;

  /// Rows in the corpus; the dense search asks for all of them so BM25 and
  /// MiniLM scores can be fused over every row that passes the region filter.
  int _corpusSize = 0;

  bool _ready = false;
  bool get isReady => _ready;

  /// Metadata fields qdrant promotes to filterable payload keys.
  ///
  /// A Filter condition on an UNDECLARED field is a documented silent no-op --
  /// it returns the same hits as `filter: null` and never throws. Without this
  /// the region gate would appear to work while doing nothing.
  static final _filterSchema = FilterSchema(
    fields: [
      for (final f in ragFilterFields)
        FilterField(name: f, type: FilterFieldType.string),
    ],
  );

  Future<void> ensureReady({
    void Function(String message)? onLog,
  }) async {
    if (_ready) return;

    onLog?.call('Loading MiniLM embedder...');
    await _embedder.load();

    final appDir = await getApplicationDocumentsDirectory();
    final store = QdrantVectorStore()..configure(_filterSchema);
    await store.initialize('${appDir.path}/$_dbDirName');
    _store = store;

    // The corpus is bundled, so it changes with the app build, not at runtime.
    // The previous implementation skipped indexing whenever documentCount > 0
    // with no check on WHAT was indexed, so an index built from an older corpus
    // would survive a swap and keep serving deleted rows.
    final docs = await loadWheatRagCorpus();
    _bm25 = Bm25Index({for (final d in docs) d.id: d.content});
    _corpusSize = docs.length;
    final fingerprint = _fingerprintOf(docs);
    final fpFile = File('${appDir.path}/$_fingerprintFile');
    final storedFp = await fpFile.exists() ? await fpFile.readAsString() : '';

    // qdrant-edge opens its shard LAZILY, on the first addDocument, because
    // that is when it learns the vector dimension. Until then the client is
    // null, and both getStats() and searchSimilar() answer as if the store
    // were empty -- searchSimilar returns const [] rather than throwing. So on
    // a warm start we must force the shard open before trusting any count, or
    // the app silently retrieves nothing from a perfectly good index.
    //
    // Priming re-adds the first document under its own id, which is an upsert
    // and therefore harmless, and costs one embedding.
    var docsInStore = 0;
    if (storedFp == fingerprint && docs.isNotEmpty) {
      final probe = await _embedder.embedBatch([docs.first.content]);
      await store.addDocument(
        id: docs.first.id,
        content: docs.first.content,
        embedding: probe.first,
        metadata: docs.first.metadataJson,
      );
      docsInStore = (await store.getStats()).documentCount;
    }

    if (storedFp == fingerprint && docsInStore == docs.length) {
      onLog?.call('RAG index up to date ($docsInStore chunks).');
    } else {
      if (docsInStore > 0) {
        onLog?.call('Corpus changed - clearing stale index '
            '($docsInStore chunks).');
        await store.clear();
      }
      onLog?.call('Indexing ${docs.length} chunks...');
      // Chunked rather than one giant call: 200 sequences padded to the longest
      // in the batch is a large transient tensor on a phone.
      const chunk = 32;
      for (var i = 0; i < docs.length; i += chunk) {
        final end = (i + chunk) < docs.length ? (i + chunk) : docs.length;
        final slice = docs.sublist(i, end);
        final vecs = await _embedder.embedBatch(
          slice.map((d) => d.content).toList(),
        );
        for (var j = 0; j < slice.length; j++) {
          await store.addDocument(
            id: slice[j].id,
            content: slice[j].content,
            embedding: vecs[j],
            metadata: slice[j].metadataJson,
          );
        }
        onLog?.call('Indexed ${i + slice.length}/${docs.length}...');
      }
      await fpFile.writeAsString(fingerprint);
      onLog?.call('Indexed ${docs.length} chunks.');
    }

    _ready = true;
  }

  /// Retrieves the top-[topK] chunks for [query], gated to what is valid for
  /// [region], then applies Selective Content Reduction.
  ///
  /// [query] MUST already be English. The corpus and the embedder are both
  /// English-only; a non-English query embeds to noise rather than failing, so
  /// callers route through the LLM to translate first.
  Future<String> retrieveContext(
    String query, {
    int topK = 3,
    RagRegion region = RagRegion.pakistan,
    void Function(String message)? onLog,
  }) async {
    final store = _store;
    if (!_ready || store == null) {
      throw StateError('WheatRagService.ensureReady() must be called first');
    }

    query = withGuideTerms(query);
    final queryEmbedding = await _embedder.embed(query);
    final results = await _hybridSearch(store, query, queryEmbedding, topK, region);
    onLog?.call('Retrieved ${results.length} chunk(s) '
        '(region gate: ${region.name})');
    if (results.isEmpty) return '';

    final scr = SelectiveContentReduction(_embedder);
    final condensed = await scr.reduce(results, queryEmbedding);
    onLog?.call('SCR condensed to ${condensed.length} segment(s)');

    return condensed.map((c) => c.condensedContent).join('\n\n---\n\n');
  }

  /// Like [retrieveContext], but keeps each passage separate with its topic
  /// and source, so the Advisor can show where an answer came from.
  /// [query] must be English (see [retrieveContext]).
  Future<List<({String id, String topic, String source, String text})>> searchPassages(
    String query, {
    int topK = 3,
    RagRegion region = RagRegion.pakistan,
  }) async {
    final store = _store;
    if (!_ready || store == null) {
      throw StateError('WheatRagService.ensureReady() must be called first');
    }
    query = withGuideTerms(query);
    final queryEmbedding = await _embedder.embed(query);
    final results = await _hybridSearch(store, query, queryEmbedding, topK, region);
    if (results.isEmpty) return const [];
    final meta = <String, Map<String, dynamic>>{
      for (final r in results)
        r.id: r.metadata == null ? const {} : (jsonDecode(r.metadata!) as Map<String, dynamic>),
    };
    final condensed = await SelectiveContentReduction(_embedder).reduce(results, queryEmbedding);
    return [
      for (final c in condensed)
        (
          id: c.id,
          topic: (meta[c.id]?['topic'] as String?) ?? '',
          source: (meta[c.id]?['source_name'] as String?) ?? '',
          text: c.condensedContent,
        ),
    ];
  }

  /// MiniLM similarity for every row that passes [region]'s filter (the
  /// store enforces it), fused 50/50 with BM25, best [topK] first.
  Future<List<RetrievalResult>> _hybridSearch(
    QdrantVectorStore store,
    String query,
    List<double> queryEmbedding,
    int topK,
    RagRegion region,
  ) async {
    final all = await store.searchSimilar(
      queryEmbedding: queryEmbedding,
      topK: _corpusSize > 0 ? _corpusSize : topK,
      filter: region.filter,
    );
    final bm25 = _bm25;
    if (bm25 == null || all.isEmpty) return all.take(topK).toList();
    final byId = {for (final r in all) r.id: r};
    final order = fuseScores({for (final r in all) r.id: r.similarity}, bm25.scores(query));
    final top = [for (final id in order.take(topK * 3)) byId[id]!];
    String topic(RetrievalResult r) =>
        r.metadata == null ? '' : ((jsonDecode(r.metadata!) as Map<String, dynamic>)['topic'] as String? ?? '');
    return preferNamedRust(query, top, topic, (r) => r.content).take(topK).toList();
  }

  Future<void> close() async {
    await _embedder.close();
    // The qdrant shard holds an exclusive lock on its write-ahead log. Without
    // closing it, a second WheatRagService in the same process fails with
    // "Can't init WAL: Kind(WouldBlock)".
    await _store?.close();
    _store = null;
    _ready = false;
  }

  /// Stable hash of what is actually indexed. Changing any row id or its
  /// embedded text changes this, forcing a rebuild.
  static String _fingerprintOf(List<RagDocument> docs) {
    final buf = StringBuffer();
    for (final d in docs) {
      buf..write(d.id)..write('|')..write(d.content)..write('||');
    }
    return sha256.convert(utf8.encode(buf.toString())).toString();
  }
}

/// Which slice of the corpus a query may be answered from.
enum RagRegion {
  /// Deployment target. Excludes rows tagged NO -- other countries' released
  /// varieties and district-specific advice.
  pakistan,

  /// Everything. For evaluation runs and debugging only, not for answering a
  /// farmer.
  unfiltered;

  Filter? get filter => switch (this) {
        RagRegion.pakistan => const Filter(
            mustNot: [
              FieldEquals(key: 'transfers_to_pakistan', value: 'NO'),
            ],
          ),
        RagRegion.unfiltered => null,
      };
}
