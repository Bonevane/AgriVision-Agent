import 'dart:math';

import 'package:flutter_gemma/flutter_gemma.dart';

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
/// The paper windows over sentences; our corpus is CSV-derived
/// "column: value" lines rather than prose, so windows are built over lines
/// instead of punctuation-delimited sentences — that's the natural
/// granularity of this data.
class SelectiveContentReduction {
  final EmbeddingModel embeddingModel;
  const SelectiveContentReduction(this.embeddingModel);

  Future<List<ScrSegment>> reduce(
    List<RetrievalResult> retrieved,
    List<double> queryEmbedding, {
    int windowSize = 3,
    int contextPad = 1,
  }) async {
    final segments = <ScrSegment>[];

    for (final doc in retrieved) {
      final lines = doc.content
          .split('\n')
          .where((l) => l.trim().isNotEmpty)
          .toList(growable: false);

      if (lines.length <= windowSize) {
        // Too short to window meaningfully — keep the whole chunk.
        segments.add(ScrSegment(
          id: doc.id,
          condensedContent: doc.content,
          score: doc.similarity,
        ));
        continue;
      }

      final windows = <String>[];
      final windowStarts = <int>[];
      for (var i = 0; i + windowSize <= lines.length; i++) {
        windows.add(lines.sublist(i, i + windowSize).join('\n'));
        windowStarts.add(i);
      }

      final windowEmbeddings = await embeddingModel.generateEmbeddings(
        windows,
        taskType: TaskType.retrievalDocument,
      );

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
      final padEnd = min(lines.length, end + contextPad);

      segments.add(ScrSegment(
        id: doc.id,
        condensedContent: lines.sublist(padStart, padEnd).join('\n'),
        score: bestScore,
      ));
    }

    segments.sort((a, b) => b.score.compareTo(a.score));
    return segments;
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
