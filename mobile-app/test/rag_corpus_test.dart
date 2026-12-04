import 'dart:io';

import 'package:csv/csv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/rag/rag_corpus_loader.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every knowledge-base row is loaded, with provenance and a region tag', () async {
    final docs = await loadWheatRagCorpus();
    // Count the rows in the bundled CSVs independently of the loader, which
    // skips any row whose column count does not match its header.
    var expected = 0;
    for (final f in Directory('assets/rag/v4').listSync().whereType<File>().where((f) => f.path.endsWith('.csv'))) {
      final rows = const CsvDecoder(dynamicTyping: false).convert(f.readAsStringSync());
      expected += rows.length - 1;
    }
    expect(docs.length, expected);
    expect(docs.map((d) => d.id).toSet().length, docs.length, reason: 'ids are unique');
    for (final d in docs) {
      expect(d.content.trim(), isNotEmpty, reason: d.id);
      expect(d.metadata['source_name'], isNotEmpty, reason: '${d.id} has no source');
      expect(['YES', 'YES_WITH_CAVEATS', 'INDICATIVE_ONLY', 'NO'], contains(d.metadata['transfers_to_pakistan']),
          reason: d.id);
    }
  });
}
