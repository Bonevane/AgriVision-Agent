"""Tier 1: vocabulary trim of a Gemma 4 .litertlm (The Vocabulary Tax's script rule).

Keeps the tokens whose characters are all Latin, Arabic-script, digits, punctuation, symbols
(emoji included) or spaces, plus the whole control block at the front (ids below the first normal piece never move)
and every non-placeholder user-defined token. A kept token's merge parents use the same
characters, so the set is merge-closed and Latin and Urdu text encode to the same pieces as
before, with new ids.

Kept tokens are renumbered in their old order. Then, in every .tflite section:
  * constant tables with 262,144 rows (embedder, the 35 per-layer tables, the decoder's and the
    drafter's output layers) keep only the kept rows, with their per-row scales;
  * activation shapes with a 262,144 dimension (the logits) get the new size;
  * small int32 constants equal to 262,144 (the lookups' bounds checks) get the new size.
The SentencePiece model keeps the same pieces in the same order. Sections listed in --drop
(default: audio) are left out, as in repack.py.

    ~/models/litert-venv/bin/python -I gemma-shrink/trim_vocab.py \\
        ~/models/gemma4/gemma-4-E2B-it.litertlm ~/models/gemma4/gemma-4-E2B-it-trim.litertlm

Needs litert-lm-builder, sentencepiece, numpy, flatbuffers.
"""
import argparse
import os
import re
import shutil
import tempfile
import unicodedata

import flatbuffers
import numpy as np
from litert_lm_builder import litertlm_builder
from litert_lm_builder import tflite_schema_py_generated as S
from sentencepiece import sentencepiece_model_pb2 as spb

V = 262144
ARABIC = [(0x0600, 0x06FF), (0x0750, 0x077F), (0x0870, 0x089F), (0x08A0, 0x08FF), (0xFB50, 0xFDFF),
          (0xFE70, 0xFEFF)]
LATIN = [(0x0000, 0x02FF), (0x0300, 0x036F), (0x1E00, 0x1EFF), (0x2C60, 0x2C7F), (0xA720, 0xA7FF)]
BITS = {S.TensorType.INT2: 2, S.TensorType.INT4: 4, S.TensorType.INT8: 8, S.TensorType.UINT8: 8,
        S.TensorType.INT16: 16, S.TensorType.FLOAT16: 16, S.TensorType.FLOAT32: 32}


def ok_char(c):
    o = ord(c)
    if c == "▁" or any(a <= o <= b for a, b in LATIN + ARABIC):
        return True
    if 0xFE00 <= o <= 0xFE0F or 0xE0020 <= o <= 0xE007F:  # variation selectors and tags (emoji)
        return True
    cat = unicodedata.category(c)
    return (cat[0] in "PSZN" and cat != "Nl") or cat in ("Cc", "Cf")  # Cf: zero-width joiner etc.


def keep_ids(sp):
    first_normal = next(i for i, p in enumerate(sp.pieces) if p.type == spb.ModelProto.SentencePiece.NORMAL)
    keep = []
    for i, p in enumerate(sp.pieces):
        if i < first_normal:
            keep.append(i)
        elif p.type == spb.ModelProto.SentencePiece.USER_DEFINED:
            if not re.fullmatch(r"<unused\d+>", p.piece):
                keep.append(i)
        elif p.type != spb.ModelProto.SentencePiece.NORMAL:
            keep.append(i)
        elif all(ok_char(c) for c in p.piece):
            keep.append(i)
    return np.array(keep, np.int64)


def trim_tokenizer(src, dst, keep):
    sp = spb.ModelProto()
    sp.ParseFromString(open(src, "rb").read())
    pieces = [sp.pieces[int(i)] for i in keep]
    new = spb.ModelProto()
    new.CopyFrom(sp)
    del new.pieces[:]
    new.pieces.extend(pieces)
    open(dst, "wb").write(new.SerializeToString())


def _np(x):
    return None if x is None else np.asarray(x)


def trim_tflite(src, dst, keep, log):
    n = len(keep)
    data = open(src, "rb").read()
    model = S.ModelT.InitFromPackedBuf(data, 0)
    done_buffers = set()
    changed = {"tables": 0, "shapes": 0, "consts": 0}
    for g in model.subgraphs or []:
        for t in g.tensors or []:
            shape = _np(t.shape)
            if shape is None or V not in shape.tolist():
                continue
            buf = model.buffers[t.buffer]
            has_data = buf.data is not None and len(buf.data) > 0
            if has_data:
                if shape[0] != V or len(shape) != 2:
                    raise SystemExit(f"{src}: constant {t.name} has a vocab dim that is not the first: {shape}")
                if t.buffer not in done_buffers:
                    bits = BITS[t.type]
                    row = shape[1] * bits // 8
                    raw = np.frombuffer(memoryview(buf.data).cast("B"), np.uint8)
                    if raw.size != V * row:
                        raise SystemExit(f"{src}: {t.name} has {raw.size} bytes, expected {V * row}")
                    buf.data = np.ascontiguousarray(raw.reshape(V, row)[keep].reshape(-1))
                    done_buffers.add(t.buffer)
                    changed["tables"] += 1
                q = t.quantization
                if q is not None and q.scale is not None and len(q.scale) == V:
                    if q.quantizedDimension not in (0, None):
                        raise SystemExit(f"{src}: {t.name} quantized on axis {q.quantizedDimension}")
                    q.scale = np.asarray(q.scale)[keep]
                    if q.zeroPoint is not None and len(q.zeroPoint) == V:
                        q.zeroPoint = np.asarray(q.zeroPoint)[keep]
            t.shape = np.where(shape == V, n, shape).astype(np.int32)
            sig = _np(t.shapeSignature)
            if sig is not None and len(sig):
                t.shapeSignature = np.where(sig == V, n, sig).astype(np.int32)
            changed["shapes"] += 1
        # small int32 constants holding the vocab size (bounds checks, reshape targets)
        for t in g.tensors or []:
            if t.type != S.TensorType.INT32:
                continue
            buf = model.buffers[t.buffer]
            if buf.data is None or not (0 < len(buf.data) <= 64) or t.buffer in done_buffers:
                continue
            vals = np.frombuffer(memoryview(buf.data).cast("B"), np.int32)
            if V in vals.tolist():
                log.append(f"  const {t.name}: {vals.tolist()} -> {np.where(vals == V, n, vals).tolist()}")
                buf.data = np.frombuffer(np.where(vals == V, n, vals).astype(np.int32).tobytes(), np.uint8)
                done_buffers.add(t.buffer)
                changed["consts"] += 1
    if any(changed.values()):  # untouched models are copied byte for byte, not re-serialised
        b = flatbuffers.Builder(1024)
        b.Finish(model.Pack(b), file_identifier=b"TFL3")
        open(dst, "wb").write(b.Output())
    return changed


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--drop", default="audio")
    ap.add_argument("--keep-ids", help="optional .npy of old ids to keep (default: script rule)")
    a = ap.parse_args()
    drop = [w.strip().lower() for w in a.drop.split(",") if w.strip()]
    dst = os.path.expanduser(a.dst)
    work = tempfile.mkdtemp(prefix="trim_", dir=os.path.dirname(os.path.abspath(dst)))
    try:
        toml_path = litertlm_builder.unpack(os.path.expanduser(a.src), work)
        toml = open(toml_path, encoding="utf-8").read()
        head, *secs = re.split(r"(?m)^\[\[section\]\]\n", toml)
        sp_path = os.path.join(work, re.search(r'data_path = "([^"]*SP_Tokenizer[^"]*)"', toml).group(1))
        sp = spb.ModelProto()
        sp.ParseFromString(open(sp_path, "rb").read())
        keep = np.load(a.keep_ids).astype(np.int64) if a.keep_ids else keep_ids(sp)
        assert len(sp.pieces) == V and np.all(np.diff(keep) > 0)
        print(f"keeping {len(keep)} of {V} tokens ({len(keep) / V:.1%}); ids below "
              f"{int(np.setdiff1d(np.arange(V), keep)[0])} unchanged")
        np.save(os.path.splitext(dst)[0] + "_keep_ids.npy", keep)
        out_secs = []
        for s in secs:
            mt = re.search(r'model_type = "([^"]+)"', s)
            dp = re.search(r'data_path = "([^"]+)"', s).group(1)
            if mt and any(w in mt.group(1).lower() for w in drop):
                print(f"drop  {dp}")
                continue
            path = os.path.join(work, dp)
            if "SP_Tokenizer" in s:
                trim_tokenizer(path, path + ".trim", keep)
                os.replace(path + ".trim", path)
                print(f"trim  {dp}")
            elif dp.endswith(".tflite"):
                log = []
                c = trim_tflite(path, path + ".trim", keep, log)
                before = os.path.getsize(path)
                if any(c.values()):
                    os.replace(path + ".trim", path)
                    print(f"trim  {dp}: {before / 1e6:.1f} -> {os.path.getsize(path) / 1e6:.1f} MB {c}")
                    print("\n".join(log)) if log else None
                else:
                    print(f"keep  {dp}")
            out_secs.append(s)
        kept_toml = os.path.join(work, "model_trim.toml")
        open(kept_toml, "w", encoding="utf-8").write(head + "".join("[[section]]\n" + s for s in out_secs))
        litertlm_builder.pack(kept_toml, dst, weights_in_model_graph=True)
        print(f"\n{a.src}: {os.path.getsize(os.path.expanduser(a.src)) / 1e6:.1f} MB -> "
              f"{dst}: {os.path.getsize(dst) / 1e6:.1f} MB")
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
