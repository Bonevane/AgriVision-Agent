import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:flutter/services.dart' show rootBundle;

/// One indexable chunk for the RAG vector store.
class RagDocument {
  /// Stable corpus row id (`rv4_0042`), allocated once from the corpus's
  /// id_registry.json and never reused. Safe to cite and to reference from
  /// the RAGAS evaluation set.
  final String id;

  /// The text that gets EMBEDDED. Deliberately only topic + content: the
  /// source citation and the (often long) confidence justification would
  /// otherwise dominate the vector for a short factual claim.
  final String content;

  /// Everything else, carried as payload rather than embedded. Includes the
  /// filterable fields declared in [ragFilterSchema].
  final Map<String, String> metadata;

  String get metadataJson => jsonEncode(metadata);

  const RagDocument({
    required this.id,
    required this.content,
    required this.metadata,
  });
}

/// Metadata keys promoted to filterable payload fields in the vector store.
///
/// IMPORTANT: these must be declared to the store up front (FilterSchema). A
/// filter condition on an UNDECLARED field is a silent no-op -- it returns the
/// same hits as `filter: null` and never throws -- so an undeclared
/// `transfers_to_pakistan` filter would appear to work while doing nothing,
/// and Indian-only variety rows would reach Pakistani users.
const ragFilterFields = <String>[
  'transfers_to_pakistan',
  'region_scope',
  'category',
];

/// Corpus files that use the prose schema (id/topic/content/...).
const _proseFiles = <String>[
  'biological_cultural_control',
  'disease_biology',
  'economics_decisions',
  'epidemiology_races',
  'fungicide_treatment',
  'general_agronomy',
  'monitoring_forecasting',
  'pakistan_agronomy',
  'resistant_varieties_genes',
  'severity_assessment',
  'spray_operations',
  'symptoms_diagnosis',
  'varieties_regional',
  'variety_agronomy',
];

/// Structured lookup tables. These have no `id`/`content` column, so each row
/// is rendered as "column: value" lines -- the right granularity for tabular
/// data, and what the desktop CSVLoader does.
const _tableFiles = <String, _TableSpec>{
  'treatment_application': _TableSpec(
    idPrefix: 'tx',
    titleColumns: ['active_ingredient', 'product_example'],
    regionColumn: 'region_validity',
  ),
  'variety_agronomy_table': _TableSpec(
    idPrefix: 'varin',
    titleColumns: ['variety_name'],
    regionColumn: 'region',
  ),
  'pakistan_variety_table': _TableSpec(
    idPrefix: 'varpk',
    titleColumns: ['variety_name'],
    regionColumn: 'zone',
  ),
};

class _TableSpec {
  final String idPrefix;
  final List<String> titleColumns;
  final String regionColumn;
  const _TableSpec({
    required this.idPrefix,
    required this.titleColumns,
    required this.regionColumn,
  });
}

/// Loads the rag_v4 corpus (Wheat-Agent/Dataset/rag_v4) bundled under
/// assets/rag/v4/.
///
/// Replaces the v2 expanded CSVs. Two schema differences matter:
///   1. v4 rows are prose, not "column: value" dumps, so only topic+content is
///      embedded and provenance travels as metadata.
///   2. Every row carries `transfers_to_pakistan`, which MUST be applied as a
///      pre-retrieval filter -- see [ragFilterFields].
Future<List<RagDocument>> loadWheatRagCorpus() async {
  final docs = <RagDocument>[];
  for (final name in _proseFiles) {
    docs.addAll(await _loadProseCsv(name));
  }
  for (final entry in _tableFiles.entries) {
    docs.addAll(await _loadTableCsv(entry.key, entry.value));
  }
  return docs;
}

Future<List<Map<String, String>>> _rows(String assetName) async {
  final raw = await rootBundle.loadString('assets/rag/v4/$assetName.csv');
  // dynamicTyping stays off so every field arrives as a String -- ids like
  // rv4_0042 and doses like "0.1%" must not be coerced.
  final rows = Csv(lineDelimiter: '\n', dynamicTyping: false).decode(raw);
  if (rows.length <= 1) return const [];
  final header = rows.first.map((h) => h.toString()).toList();
  final out = <Map<String, String>>[];
  for (var r = 1; r < rows.length; r++) {
    final row = rows[r];
    if (row.length != header.length) continue;
    out.add({
      for (var c = 0; c < header.length; c++) header[c]: row[c].toString(),
    });
  }
  return out;
}

Future<List<RagDocument>> _loadProseCsv(String name) async {
  final docs = <RagDocument>[];
  for (final row in await _rows(name)) {
    final id = row['id'] ?? '';
    if (id.isEmpty) continue;
    docs.add(RagDocument(
      id: id,
      // Embed the claim, not its paperwork.
      content: '${row['topic'] ?? ''}\n${row['content'] ?? ''}'.trim(),
      metadata: {
        'category': row['category'] ?? name,
        'topic': row['topic'] ?? '',
        'source_name': row['source_name'] ?? '',
        'source_url': row['source_url'] ?? '',
        'confidence': row['confidence'] ?? '',
        'region_scope': row['region_scope'] ?? '',
        'transfers_to_pakistan': row['transfers_to_pakistan'] ?? '',
        'candidate_id': row['candidate_id'] ?? '',
        'schema': 'prose',
      },
    ));
  }
  return docs;
}

Future<List<RagDocument>> _loadTableCsv(String name, _TableSpec spec) async {
  final docs = <RagDocument>[];
  var i = 0;
  for (final row in await _rows(name)) {
    i++;
    final lines = <String>[];
    row.forEach((k, v) {
      if (v.trim().isEmpty) return;
      // 'source' and 'confidence' are provenance, not retrievable content.
      if (k == 'source' || k == 'confidence') return;
      lines.add('$k: $v');
    });
    if (lines.isEmpty) continue;
    final title = spec.titleColumns
        .map((c) => row[c] ?? '')
        .where((v) => v.trim().isNotEmpty)
        .join(' - ');
    final region = row[spec.regionColumn] ?? '';
    docs.add(RagDocument(
      id: '${spec.idPrefix}_${i.toString().padLeft(3, '0')}',
      content: lines.join('\n'),
      metadata: {
        'category': name,
        'topic': title,
        'source_name': row['source'] ?? '',
        'source_url': '',
        'confidence': row['confidence'] ?? '',
        'region_scope': region,
        // Table rows carry an explicit tag where the corpus provides one;
        // otherwise infer conservatively from the region column so a
        // Pakistan-filtered query can never silently pick up US label rates.
        'transfers_to_pakistan':
            row['transfers_to_pakistan'] ?? _inferTransfer(region),
        'candidate_id': '',
        'schema': 'table',
      },
    ));
  }
  return docs;
}

String _inferTransfer(String region) {
  final r = region.toLowerCase();
  if (r.contains('pakistan')) return 'YES';
  if (r.contains('united states') || r.contains('spain') || r.contains('gujarat')) {
    return 'INDICATIVE_ONLY';
  }
  if (r.contains('india') || r.contains('punjab')) return 'INDICATIVE_ONLY';
  return 'YES_WITH_CAVEATS';
}
