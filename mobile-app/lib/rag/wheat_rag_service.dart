import 'package:flutter_gemma/flutter_gemma.dart';
import 'package:path_provider/path_provider.dart';

import 'rag_corpus_loader.dart';
import 'selective_content_reduction.dart';

/// On-device RAG over the wheat rust treatment/variety knowledge base.
///
/// Right-sized for the current corpus (49 rows): flutter_gemma_rag_qdrant
/// auto-brute-forces below ~20k points (its own docs say this is already
/// faster than a Dart-side HNSW at typical RAG corpus sizes), so there's no
/// hand-rolled clustering/index-partitioning here — the same API would
/// transparently scale to real ANN search if the corpus grows well beyond
/// that, without this class needing to change.
class WheatRagService {
  static const _modelUrl =
      'https://huggingface.co/litert-community/embeddinggemma-300m/resolve/main/embeddinggemma-300M_seq256_mixed-precision.tflite';
  static const _tokenizerUrl =
      'https://huggingface.co/litert-community/embeddinggemma-300m/resolve/main/sentencepiece.model';
  static const _dbDirName = 'wheat_rag_qdrant';

  // litert-community/embeddinggemma-300m is a gated HF repo (401 without
  // auth) — unlike gemma-4-E2B-it-litert-lm, which isn't gated. Pass a
  // token with access to the repo via --dart-define=HF_TOKEN=hf_xxx at
  // build time; never hardcode a real token here (this file is source
  // controlled).
  static const _hfToken = String.fromEnvironment('HF_TOKEN');
  static String? get _tokenOrNull => _hfToken.isEmpty ? null : _hfToken;

  bool _ready = false;
  bool get isReady => _ready;

  Future<void> ensureReady({
    void Function(String message)? onLog,
    void Function(int progressPercent)? onModelProgress,
    void Function(int progressPercent)? onTokenizerProgress,
  }) async {
    if (_ready) return;

    onLog?.call('Installing EmbeddingGemma 300M (model + tokenizer)...');
    // install() is idempotent — safe to call every time, skips re-download
    // if already installed.
    await FlutterGemma.installEmbedder()
        .modelFromNetwork(_modelUrl, token: _tokenOrNull)
        .tokenizerFromNetwork(_tokenizerUrl, token: _tokenOrNull)
        .withModelProgress((p) => onModelProgress?.call(p))
        .withTokenizerProgress((p) => onTokenizerProgress?.call(p))
        .install();

    if (FlutterGemmaPlugin.instance.initializedEmbeddingModel == null) {
      onLog?.call('Creating embedding model instance...');
      await FlutterGemmaPlugin.instance.createEmbeddingModel();
    }

    final appDir = await getApplicationDocumentsDirectory();
    final dbPath = '${appDir.path}/$_dbDirName';
    onLog?.call('Opening RAG vector store...');
    await FlutterGemmaPlugin.instance.initializeVectorStore(dbPath);

    final stats = await FlutterGemmaPlugin.instance.getVectorStoreStats();
    if (stats.documentCount > 0) {
      onLog?.call('RAG index already built (${stats.documentCount} chunks).');
    } else {
      onLog?.call('Indexing wheat rust knowledge base...');
      final docs = await loadWheatRagCorpus();
      final embeddingModel = FlutterGemmaPlugin.instance.initializedEmbeddingModel!;
      // Batched into one call rather than one embed-call per row — same
      // lesson as the vision classifier: per-item native calls in a loop
      // pay real per-call overhead that batching avoids.
      final embeddings = await embeddingModel.generateEmbeddings(
        docs.map((d) => d.content).toList(),
        taskType: TaskType.retrievalDocument,
      );
      for (var i = 0; i < docs.length; i++) {
        await FlutterGemmaPlugin.instance.addDocumentWithEmbedding(
          id: docs[i].id,
          content: docs[i].content,
          embedding: embeddings[i],
          metadata: docs[i].metadataJson,
        );
      }
      onLog?.call('Indexed ${docs.length} chunks.');
    }

    _ready = true;
  }

  /// Retrieves the top-[topK] chunks for [query] via EcoVector-equivalent
  /// vector search (handled natively by qdrant-edge), then applies Selective
  /// Content Reduction to trim each chunk down to its most query-relevant
  /// window before returning — so the caller gets a short, high-signal
  /// context block instead of full raw chunks.
  Future<String> retrieveContext(
    String query, {
    int topK = 3,
    void Function(String message)? onLog,
  }) async {
    if (!_ready) {
      throw StateError('WheatRagService.ensureReady() must be called first');
    }

    final results = await FlutterGemmaPlugin.instance.searchSimilar(
      query: query,
      topK: topK,
    );
    onLog?.call('Retrieved ${results.length} chunk(s) from the knowledge base');
    if (results.isEmpty) return '';

    final embeddingModel = FlutterGemmaPlugin.instance.initializedEmbeddingModel!;
    final queryEmbedding = await embeddingModel.generateEmbedding(
      query,
      taskType: TaskType.retrievalQuery,
    );

    final scr = SelectiveContentReduction(embeddingModel);
    final condensed = await scr.reduce(results, queryEmbedding);
    onLog?.call('SCR condensed to ${condensed.length} segment(s)');

    return condensed.map((c) => c.condensedContent).join('\n\n---\n\n');
  }
}
