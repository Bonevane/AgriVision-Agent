"""Width pruning: keep only some of the feed-forward units of chosen layers in a Gemma 4 E2B
.litertlm (layers 15-34 have double-wide MLPs, 12,288 units, about 3/4 of the decoder's
weights). For each layer the gate and up weights keep the chosen rows (and their per-row
scales), the down weight keeps the matching columns, and the shapes of the tensors between them
shrink to match. Nothing else in the graph changes.

    ~/models/litert-venv/bin/python -I gemma-shrink/width_prune.py SRC.litertlm DST.litertlm \\
        --layers 15-34 --keep 6144 [--order keep.npz]

--order: an .npz with one array per layer ("L20" -> unit indices, most important first, e.g.
from heal/width_scores.py); without it the first --keep units are kept (for memory tests only).
An optional --ints .npz (export_diff.py run with the same --width-* options) applies the
retrained changes to the kept integers; apply the rest of that diff first with
heal/apply_diff.py --skip-mlp 15-34.
"""
import argparse
import os
import re
import shutil
import sys
import tempfile

import flatbuffers
import numpy as np
from litert_lm_builder import litertlm_builder
from litert_lm_builder import tflite_schema_py_generated as S

sys.path[:0] = [os.path.join(os.path.dirname(os.path.abspath(__file__)), "heal"), os.path.dirname(os.path.abspath(__file__))]
from google_weights import BITS, pack, unpack  # noqa: E402

LAYER = re.compile(r"/layer_(\d+)/")
HF = "model.language_model.layers.{L}.mlp.{p}_proj.weight"


def _name(t):
    n = t.name
    return n.decode() if isinstance(n, bytes) else (n or "")


def parse_layers(s):
    out = set()
    for part in s.split(","):
        if "-" in part:
            a, b = part.split("-")
            out.update(range(int(a), int(b) + 1))
        elif part.strip():
            out.add(int(part))
    return sorted(out)


def width_prune(model, keep_idx, ints=None):
    """keep_idx: {layer: sorted unit indices}. Edits model in place; returns bytes saved."""
    done_buf, saved = set(), 0
    sig = sorted({sd.subgraphIndex for sd in model.signatureDefs})
    for gi in sig:
        g = model.subgraphs[gi]
        for t in g.tensors:
            n = _name(t)
            m = LAYER.search(n)
            if not m or "/mlp/" not in n:
                continue
            L = int(m.group(1))
            if L not in keep_idx:
                continue
            K = keep_idx[L]
            shape = [int(x) for x in t.shape]
            buf = model.buffers[t.buffer]
            is_w = t.type in BITS and buf.data is not None and len(buf.data) > 0
            if is_w:
                kind = "gate" if "gating_einsum1" in n else "up" if "gating_einsum2" in n else "down" if "/linear/" in n else None
                if kind is None:
                    continue
                bits = BITS[t.type]
                F = shape[0] if kind != "down" else shape[1]
                if t.buffer not in done_buf:
                    q = unpack(bytes(buf.data), bits, int(np.prod(shape))).reshape(shape)
                    q = q[K] if kind != "down" else q[:, K]
                    key = HF.format(L=L, p=kind)
                    if ints is not None and key + "|idx" in ints:  # export_diff.py --width-* output
                        q = q.copy().reshape(-1)
                        q[ints[key + "|idx"]] = ints[key + "|val"]
                        q = q.reshape(len(K), shape[1]) if kind != "down" else q.reshape(shape[0], len(K))
                    before = len(buf.data)
                    buf.data = np.frombuffer(pack(q, bits), np.uint8)
                    saved += before - len(buf.data)
                    done_buf.add(t.buffer)
                if kind != "down":
                    t.quantization.scale = np.asarray(t.quantization.scale, np.float32)[K]
                    t.quantization.zeroPoint = np.asarray(t.quantization.zeroPoint)[K]
                    t.shape = np.array([len(K), shape[1]], np.int32)
                else:
                    t.shape = np.array([shape[0], len(K)], np.int32)
                if t.shapeSignature is not None and len(t.shapeSignature):
                    t.shapeSignature = np.array(t.shape, np.int32)
            else:
                # activations between gate/up and down: [..., F] -> [..., k]
                F = 12288 if L >= 15 else 6144
                if shape and shape[-1] == F:
                    shape[-1] = len(K)
                    t.shape = np.array(shape, np.int32)
                    if t.shapeSignature is not None and len(t.shapeSignature):
                        ss = [int(x) for x in t.shapeSignature]
                        ss[-1] = len(K)
                        t.shapeSignature = np.array(ss, np.int32)
    return saved


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--layers", default="15-34")
    ap.add_argument("--keep", type=int, required=True)
    ap.add_argument("--order", help=".npz of unit orders per layer (L<n>)")
    ap.add_argument("--ints", help="export_diff.py .npz (width mode) with the retrained changes")
    a = ap.parse_args()
    layers = parse_layers(a.layers)
    order = np.load(a.order) if a.order else None
    keep_idx = {}
    for L in layers:
        F = 12288 if L >= 15 else 6144
        o = order[f"L{L}"] if order is not None else np.arange(F)
        keep_idx[L] = np.sort(np.asarray(o[:a.keep], np.int64))
    ints = dict(np.load(a.ints)) if a.ints else None
    work = tempfile.mkdtemp(prefix="width_", dir=os.path.dirname(os.path.abspath(a.dst)))
    try:
        toml = litertlm_builder.unpack(os.path.expanduser(a.src), work)
        t = open(toml, encoding="utf-8").read()
        dec = os.path.join(work, re.search(r'data_path = "([^"]*prefill_decode[^"]*)"', t).group(1))
        model = S.ModelT.InitFromPackedBuf(open(dec, "rb").read(), 0)
        saved = width_prune(model, keep_idx, ints)
        b = flatbuffers.Builder(1024)
        b.Finish(model.Pack(b), file_identifier=b"TFL3")
        open(dec, "wb").write(b.Output())
        litertlm_builder.pack(toml, a.dst, weights_in_model_graph=True)
        print(f"layers {layers[0]}..{layers[-1]} keep {a.keep}: {saved / 1e6:.1f} MB of weights removed -> "
              f"{a.dst} {os.path.getsize(a.dst) / 1e6:.1f} MB")
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
