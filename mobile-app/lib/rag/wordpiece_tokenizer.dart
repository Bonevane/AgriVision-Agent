/// BERT WordPiece tokenizer for all-MiniLM-L6-v2 (uncased).
///
/// Needed because flutter_gemma's LiteRT embedding backend is SentencePiece-only
/// with Gemma's special-token ids hardcoded, so a WordPiece model cannot load
/// through it. MiniLM runs on flutter_onnxruntime instead (already used for the
/// vision models), which means tokenisation happens here.
///
/// Implements the standard BERT pipeline: text cleaning, lowercasing and accent
/// stripping, punctuation splitting, then greedy longest-match-first WordPiece.
/// Verified against HuggingFace `BertTokenizerFast` output in
/// test/wordpiece_tokenizer_test.dart -- if that test fails, embeddings are
/// silently wrong rather than absent, so do not skip it.
class WordPieceTokenizer {
  final Map<String, int> vocab;
  final int clsId;
  final int sepId;
  final int padId;
  final int unkId;

  /// all-MiniLM-L6-v2 is trained with max_seq_length = 256.
  final int maxLength;

  WordPieceTokenizer._({
    required this.vocab,
    required this.clsId,
    required this.sepId,
    required this.padId,
    required this.unkId,
    this.maxLength = 256,
  });

  /// Builds a tokenizer from a `vocab.txt` (one token per line, id = line no).
  factory WordPieceTokenizer.fromVocabText(String vocabText,
      {int maxLength = 256}) {
    final vocab = <String, int>{};
    final lines = vocabText.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final tok = lines[i].trimRight();
      if (tok.isEmpty && i == lines.length - 1) continue;
      vocab[tok] = i;
    }
    int req(String t) {
      final v = vocab[t];
      if (v == null) throw StateError('vocab.txt is missing required token $t');
      return v;
    }

    return WordPieceTokenizer._(
      vocab: vocab,
      clsId: req('[CLS]'),
      sepId: req('[SEP]'),
      padId: req('[PAD]'),
      unkId: req('[UNK]'),
      maxLength: maxLength,
    );
  }

  /// Token ids for one string, including [CLS] / [SEP], truncated to
  /// [maxLength]. Not padded -- padding is applied per batch.
  List<int> encode(String text) {
    final ids = <int>[clsId];
    for (final word in _basicTokenize(text)) {
      for (final piece in _wordPiece(word)) {
        if (ids.length >= maxLength - 1) break;
        ids.add(piece);
      }
      if (ids.length >= maxLength - 1) break;
    }
    ids.add(sepId);
    return ids;
  }

  // --- basic tokenizer -------------------------------------------------

  static const _accents = {
    'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a',
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
    'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
    'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
    'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
    'ñ': 'n', 'ç': 'c', 'ý': 'y', 'ÿ': 'y',
  };

  List<String> _basicTokenize(String text) {
    final buf = StringBuffer();
    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      // Strip control characters; normalise all whitespace to a space.
      if (rune == 0 || rune == 0xFFFD) continue;
      if (_isWhitespace(rune)) {
        buf.write(' ');
        continue;
      }
      if (_isControl(rune)) continue;
      final lower = ch.toLowerCase();
      final folded = _accents[lower] ?? lower;
      if (_isPunctuation(folded.codeUnitAt(0))) {
        // Each punctuation character becomes its own token.
        buf..write(' ')..write(folded)..write(' ');
      } else {
        buf.write(folded);
      }
    }
    return buf
        .toString()
        .split(' ')
        .where((w) => w.isNotEmpty)
        .toList(growable: false);
  }

  static bool _isWhitespace(int c) =>
      c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x0C;

  static bool _isControl(int c) =>
      (c < 0x20 && !_isWhitespace(c)) || (c >= 0x7F && c <= 0x9F);

  static bool _isPunctuation(int c) =>
      (c >= 33 && c <= 47) ||
      (c >= 58 && c <= 64) ||
      (c >= 91 && c <= 96) ||
      (c >= 123 && c <= 126);

  // --- wordpiece -------------------------------------------------------

  static const _maxCharsPerWord = 100;

  List<int> _wordPiece(String word) {
    if (word.length > _maxCharsPerWord) return [unkId];
    final out = <int>[];
    var start = 0;
    while (start < word.length) {
      var end = word.length;
      int? found;
      while (start < end) {
        final sub = start == 0 ? word.substring(start, end)
                               : '##${word.substring(start, end)}';
        final id = vocab[sub];
        if (id != null) {
          found = id;
          break;
        }
        end--;
      }
      if (found == null) return [unkId]; // whole word is unknown
      out.add(found);
      start = end;
    }
    return out;
  }
}
