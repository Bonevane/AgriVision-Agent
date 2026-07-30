import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:flutter/services.dart' show rootBundle;

/// One indexable chunk for the RAG vector store.
class RagDocument {
  final String id;
  final String content;
  final String metadataJson;
  const RagDocument({
    required this.id,
    required this.content,
    required this.metadataJson,
  });
}

/// Loads the expanded wheat rust treatment + variety CSVs (see
/// Wheat-Agent/Dataset/rag_v2) bundled as assets, turning each row into one
/// RagDocument — "column: value" per line, matching the desktop agent's
/// CSVLoader row format so results stay comparable between the two.
Future<List<RagDocument>> loadWheatRagCorpus() async {
  final docs = <RagDocument>[];
  docs.addAll(await _loadCsvAsDocuments(
    assetPath: 'assets/rag/wheat_rust_treatment_expanded.csv',
    idPrefix: 'treatment',
    categoryColumn: 'rust_type',
    sourceLabel: 'treatment',
  ));
  docs.addAll(await _loadCsvAsDocuments(
    assetPath: 'assets/rag/wheat_varieties_expanded.csv',
    idPrefix: 'variety',
    categoryColumn: 'wheat_type',
    sourceLabel: 'variety',
  ));
  return docs;
}

Future<List<RagDocument>> _loadCsvAsDocuments({
  required String assetPath,
  required String idPrefix,
  required String categoryColumn,
  required String sourceLabel,
}) async {
  final raw = await rootBundle.loadString(assetPath);
  final rows = Csv().decode(raw);
  if (rows.length <= 1) return [];

  final header = rows.first.map((h) => h.toString()).toList();
  final categoryIdx = header.indexOf(categoryColumn);

  final docs = <RagDocument>[];
  for (var r = 1; r < rows.length; r++) {
    final row = rows[r];
    if (row.length != header.length) continue;

    final lines = [
      for (var c = 0; c < header.length; c++) '${header[c]}: ${row[c]}',
    ];
    final category = categoryIdx >= 0 ? row[categoryIdx].toString() : 'general';

    docs.add(RagDocument(
      id: '${idPrefix}_$r',
      content: lines.join('\n'),
      metadataJson: jsonEncode({'source': sourceLabel, 'category': category}),
    ));
  }
  return docs;
}
