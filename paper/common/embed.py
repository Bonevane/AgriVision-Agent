"""all-MiniLM-L6-v2, the app's int8 ONNX and vocab, mean-pooled and
L2-normalised like mobile-app/lib/rag/minilm_embedder.dart (max 256 tokens)."""
import os

import numpy as np
import onnxruntime as ort
from tokenizers import BertWordPieceTokenizer

from .kb import ROOT

MODEL = os.path.join(ROOT, "mobile-app", "assets", "models", "minilm_l6_v2_qint8.onnx")
VOCAB = os.path.join(ROOT, "mobile-app", "assets", "rag", "minilm_vocab.txt")


class MiniLM:
    def __init__(self, max_len=256):
        self.tok = BertWordPieceTokenizer(VOCAB, lowercase=True, strip_accents=True)
        self.tok.enable_truncation(max_len)
        self.sess = ort.InferenceSession(MODEL, providers=["CPUExecutionProvider"])

    def embed(self, texts, batch=32):
        out = []
        for i in range(0, len(texts), batch):
            enc = self.tok.encode_batch(list(texts[i:i + batch]))
            n = max(len(e.ids) for e in enc)
            ids = np.zeros((len(enc), n), np.int64)
            mask = np.zeros((len(enc), n), np.int64)
            for b, e in enumerate(enc):
                ids[b, :len(e.ids)] = e.ids
                mask[b, :len(e.ids)] = 1
            h = self.sess.run(["last_hidden_state"], {"input_ids": ids, "attention_mask": mask,
                                                       "token_type_ids": np.zeros_like(ids)})[0]
            v = (h * mask[..., None]).sum(1) / np.maximum(mask.sum(1, keepdims=True), 1)
            out.append(v / np.linalg.norm(v, axis=1, keepdims=True))
        return np.concatenate(out) if out else np.zeros((0, 384), np.float32)
