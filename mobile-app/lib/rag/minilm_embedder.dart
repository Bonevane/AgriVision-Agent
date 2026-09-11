import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import 'wordpiece_tokenizer.dart';

/// On-device sentence embeddings with all-MiniLM-L6-v2 (ONNX, int8, ~23 MB).
///
/// Chosen over EmbeddingGemma-300m for three reasons: it is ~10x smaller, it is
/// ungated Apache-2.0 (EmbeddingGemma requires accepting Google's terms and a
/// HF token, which would have to be baked into the app binary), and it is the
/// same retriever used by the ADRE paper we compare against.
///
/// It is ENGLISH-ONLY. Non-English queries must be translated to English before
/// embedding -- see WheatRagService, which routes them through the LLM first.
/// Embedding Urdu directly against this model returns a near-meaningless vector
/// rather than failing loudly, so that translation step is load-bearing.
class MiniLmEmbedder {
  static const modelAsset = 'assets/models/minilm_l6_v2_qint8.onnx';
  static const vocabAsset = 'assets/rag/minilm_vocab.txt';

  /// all-MiniLM-L6-v2 hidden size.
  static const dimension = 384;

  OrtSession? _session;
  WordPieceTokenizer? _tokenizer;

  bool get isLoaded => _session != null;

  Future<void> load() async {
    if (_session != null) return;
    _tokenizer = WordPieceTokenizer.fromVocabText(
      await rootBundle.loadString(vocabAsset),
    );
    final ort = OnnxRuntime();
    // useArena: false for the same reason as the vision models -- ORT's memory
    // arena never shrinks back, which matters on a phone already holding an
    // LLM and a segmenter.
    _session = await ort.createSessionFromAsset(
      modelAsset,
      options: OrtSessionOptions(useArena: false),
    );
  }

  Future<void> close() async {
    await _session?.close();
    _session = null;
  }

  /// Embeds [texts] in one inference call. Returns L2-normalised vectors, so
  /// cosine similarity is a plain dot product.
  Future<List<List<double>>> embedBatch(List<String> texts) async {
    final session = _session;
    final tokenizer = _tokenizer;
    if (session == null || tokenizer == null) {
      throw StateError('MiniLmEmbedder.load() must be called first');
    }
    if (texts.isEmpty) return const [];

    final encoded = texts.map(tokenizer.encode).toList(growable: false);
    final maxLen = encoded.map((e) => e.length).reduce(max);
    final batch = encoded.length;

    // Pad to the longest sequence in THIS batch rather than to maxLength:
    // padding to 256 when the batch's longest is 60 quadruples the compute for
    // nothing.
    final ids = Int64List(batch * maxLen);
    final mask = Int64List(batch * maxLen);
    final types = Int64List(batch * maxLen);
    for (var b = 0; b < batch; b++) {
      final row = encoded[b];
      for (var t = 0; t < row.length; t++) {
        ids[b * maxLen + t] = row[t];
        mask[b * maxLen + t] = 1;
      }
      for (var t = row.length; t < maxLen; t++) {
        ids[b * maxLen + t] = tokenizer.padId;
      }
    }

    final shape = [batch, maxLen];
    final idsTensor = await OrtValue.fromList(ids, shape);
    final maskTensor = await OrtValue.fromList(mask, shape);
    final typesTensor = await OrtValue.fromList(types, shape);

    Map<String, OrtValue>? outputs;
    try {
      outputs = await session.run({
        'input_ids': idsTensor,
        'attention_mask': maskTensor,
        'token_type_ids': typesTensor,
      });
      final hidden = outputs['last_hidden_state']!;
      // asList() returns the tensor's nested shape ([batch][seq][dim]) rather
      // than a flat buffer, so flatten before pooling. Assuming flat here
      // throws 'List<dynamic> is not a subtype of num' at runtime -- it does
      // not fail at analysis time, which is why this needs a device test.
      final flat = _flatten(await hidden.asList());
      return _meanPoolAndNormalise(flat, mask, batch, maxLen);
    } finally {
      // OrtValue wraps a native direct buffer, invisible to Dart's GC, so it
      // must be released explicitly or the batch leaks native memory.
      await idsTensor.dispose();
      await maskTensor.dispose();
      await typesTensor.dispose();
      if (outputs != null) {
        for (final v in outputs.values) {
          await v.dispose();
        }
      }
    }
  }

  Future<List<double>> embed(String text) async =>
      (await embedBatch([text])).single;

  /// Flattens an arbitrarily nested numeric list into a flat `List<num>`.
  static List<num> _flatten(List<dynamic> nested) {
    final out = <num>[];
    void walk(dynamic v) {
      if (v is num) {
        out.add(v);
      } else if (v is List) {
        for (final e in v) {
          walk(e);
        }
      } else {
        throw StateError('Unexpected element in model output: ${v.runtimeType}');
      }
    }

    walk(nested);
    return out;
  }

  /// Mean-pools token vectors over non-padding positions, then L2-normalises.
  /// This is what sentence-transformers does for this model; taking the [CLS]
  /// vector instead would give systematically worse similarities.
  static List<List<double>> _meanPoolAndNormalise(
    List<num> flat,
    Int64List mask,
    int batch,
    int seqLen,
  ) {
    final out = <List<double>>[];
    for (var b = 0; b < batch; b++) {
      final vec = List<double>.filled(dimension, 0);
      var count = 0;
      for (var t = 0; t < seqLen; t++) {
        if (mask[b * seqLen + t] == 0) continue;
        count++;
        final base = (b * seqLen + t) * dimension;
        for (var d = 0; d < dimension; d++) {
          vec[d] += flat[base + d].toDouble();
        }
      }
      if (count > 0) {
        for (var d = 0; d < dimension; d++) {
          vec[d] /= count;
        }
      }
      var norm = 0.0;
      for (final v in vec) {
        norm += v * v;
      }
      norm = sqrt(norm);
      if (norm > 0) {
        for (var d = 0; d < dimension; d++) {
          vec[d] /= norm;
        }
      }
      out.add(vec);
    }
    return out;
  }
}
