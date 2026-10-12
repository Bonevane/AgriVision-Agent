import 'dart:math';

import 'package:flutter_gemma/flutter_gemma.dart';

import 'minilm_embedder.dart';

class ScrSegment {
  final String id;
  final String condensedContent;
  final double score;
  const ScrSegment({
    required this.id,
    required this.condensedContent,
    required this.score,
  });
}

/// Selective Content Reduction (SCR), the second half of MobileRAG
/// (arXiv 2507.01079): rather than feeding full retrieved chunks to the LLM,
/// score sliding windows within each chunk against the query, keep only the
/// best-scoring window (+ a little context padding), and reorder by that
/// finer-grained score. Shrinks prompt size without a separate re-ranker
/// model.
///
/// Granularity is chosen per chunk. rag_v4 has two shapes:
///   * prose rows (topic + a paragraph of claim text) -> window over SENTENCES,
///     as the paper specifies;
///   * structured table rows ("column: value" per line) -> window over LINES,
///     which is the natural unit there.
/// Windowing prose over lines would be a no-op (a paragraph is one line), and
/// windowing a table row over sentences would merge unrelated fields, so the
/// unit is selected from the chunk's own shape rather than fixed.
class SelectiveContentReduction {
  final MiniLmEmbedder embeddingModel;
  const SelectiveContentReduction(this.embeddingModel);

  Future<List<ScrSegment>> reduce(
    List<RetrievalResult> retrieved,
    List<double> queryEmbedding, {
    int windowSize = 3,
    int contextPad = 1,
  }) async {
    final segments = <ScrSegment>[];
    final shortChunks = <RetrievalResult>[];

    for (final doc in retrieved) {
      final units = _segment(doc.content);

      if (units.length <= windowSize) {
        // Too short to window. Score it the SAME way as a window rather than
        // passing doc.similarity through: whole-document similarity and
        // max-over-windows similarity are different distributions, and mixing
        // them in one sort systematically ranks long chunks above short ones
        // regardless of relevance.
        shortChunks.add(doc);
        continue;
      }

      final windows = <String>[];
      final windowStarts = <int>[];
      for (var i = 0; i + windowSize <= units.length; i++) {
        windows.add(units.sublist(i, i + windowSize).join(' '));
        windowStarts.add(i);
      }

      final windowEmbeddings = await embeddingModel.embedBatch(windows);

      var bestWindow = 0;
      var bestScore = double.negativeInfinity;
      for (var i = 0; i < windowEmbeddings.length; i++) {
        final score = _cosineSimilarity(queryEmbedding, windowEmbeddings[i]);
        if (score > bestScore) {
          bestScore = score;
          bestWindow = i;
        }
      }

      final start = windowStarts[bestWindow];
      final end = start + windowSize;
      final padStart = max(0, start - contextPad);
      final padEnd = min(units.length, end + contextPad);

      segments.add(ScrSegment(
        id: doc.id,
        condensedContent: units.sublist(padStart, padEnd).join(' '),
        score: bestScore,
      ));
    }

    // Score the un-windowed chunks on the same scale before ranking.
    if (shortChunks.isNotEmpty) {
      final embeddings = await embeddingModel.embedBatch(
        shortChunks.map((d) => d.content).toList(),
      );
      for (var i = 0; i < shortChunks.length; i++) {
        segments.add(ScrSegment(
          id: shortChunks[i].id,
          condensedContent: shortChunks[i].content,
          score: _cosineSimilarity(queryEmbedding, embeddings[i]),
        ));
      }
    }

    segments.sort((a, b) => b.score.compareTo(a.score));
    return segments;
  }

  /// Splits a chunk into scoring units: lines for "column: value" table rows,
  /// sentences for prose.
  static List<String> _segment(String content) {
    final lines = content
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList(growable: false);
    final looksTabular = lines.length > 2 &&
        lines.where((l) => RegExp(r'^[a-z_]+:\s').hasMatch(l)).length >
            lines.length / 2;
    if (looksTabular) return lines;
    return content
        .split(RegExp(r'(?<=[.!?])\s+|\n'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
  }

  double _cosineSimilarity(List<double> a, List<double> b) {
    var dot = 0.0, normA = 0.0, normB = 0.0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }
    if (normA == 0 || normB == 0) return 0;
    return dot / (sqrt(normA) * sqrt(normB));
  }
}
