import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wheat_agent_mobile/rag/wordpiece_tokenizer.dart';

/// Golden test against HuggingFace `tokenizers` output for
/// sentence-transformers/all-MiniLM-L6-v2.
///
/// A tokenizer bug does not throw -- it silently produces different token ids,
/// so embeddings drift and retrieval quietly degrades. These goldens were
/// generated with the official tokenizer.json (BertNormalizer, lowercase=true,
/// strip_accents=null which BERT resolves to follow lowercase).
void main() {
  late WordPieceTokenizer tok;

  setUpAll(() {
    final vocab = File('assets/rag/minilm_vocab.txt').readAsStringSync();
    tok = WordPieceTokenizer.fromVocabText(vocab);
  });

  const cases = <(String, List<int>)>[
    (
      'How much water should I mix for a yellow rust spray per acre?',
      <int>[101, 2129, 2172, 2300, 2323, 1045, 4666, 2005, 1037, 3756, 18399, 12509, 2566, 7456, 1029, 102],
    ),
    (
      'Nativo 75 WG at 120 g/acre in 200 litres of water.',
      <int>[101, 14085, 20984, 4293, 1059, 2290, 2012, 6036, 1043, 1013, 7456, 1999, 3263, 25783, 1997, 2300, 1012, 102],
    ),
    (
      'PBW 343 carried Yr27, derived from Selkirk.',
      <int>[101, 1052, 2497, 2860, 27810, 3344, 1061, 2099, 22907, 1010, 5173, 2013, 7367, 23913, 1012, 102],
    ),
    (
      'propiconazole 25 EC @ 1 ml/l; PHI 40 days (CIB&RC).',
      <int>[101, 17678, 28524, 10936, 9890, 2423, 14925, 1030, 1015, 19875, 1013, 1048, 1025, 13569, 2871, 2420, 1006, 25022, 2497, 1004, 22110, 1007, 1012, 102],
    ),
    (
      'Puccinia striiformis f. sp. tritici -- an obligate biotroph.',
      <int>[101, 16405, 14693, 6200, 2358, 3089, 22631, 2483, 1042, 1012, 11867, 1012, 13012, 4588, 2072, 1011, 1011, 2019, 27885, 14715, 2618, 16012, 13181, 8458, 1012, 102],
    ),
  ];

  test('vocab loads with the expected size and special tokens', () {
    expect(tok.vocab.length, 30522);
    expect(tok.clsId, 101);
    expect(tok.sepId, 102);
    expect(tok.padId, 0);
    expect(tok.unkId, 100);
  });

  test('matches HuggingFace token ids on domain sentences', () {
    for (final (text, expected) in cases) {
      expect(tok.encode(text), expected, reason: 'mismatch for: $text');
    }
  });

  test('truncates to maxLength including [CLS] and [SEP]', () {
    final long = List.filled(500, 'wheat rust').join(' ');
    final ids = tok.encode(long);
    expect(ids.length, lessThanOrEqualTo(tok.maxLength));
    expect(ids.first, tok.clsId);
    expect(ids.last, tok.sepId);
  });
}
