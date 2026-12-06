"""Depth pruning without retraining: drop whole transformer layers from Gemma 4 E2B's decoder.

Gemma 4 E2B has 35 layers; layers 15-34 keep no KV cache of their own (they read the cache of
earlier layers), so removing one leaves the decoder's inputs and outputs unchanged. In every
subgraph (decode, prefill_128, prefill_1024, verify) the residual stream that layer L hands to
layer L+1 is replaced by the one layer L-1 handed to it; every operation that then feeds no
output is deleted, and the weights no operation reads any more are emptied, so the file and
the runtime's copy of the weights shrink.

    ~/models/litert-venv/bin/python -I gemma-shrink/prune_layers.py SRC.litertlm DST.litertlm --drop 20,24,28
    ~/models/litert-venv/bin/python -I gemma-shrink/prune_layers.py SRC.litertlm --list   (layers and sizes)

Each dropped layer is checked: no remaining operation may read anything it computed.
"""
import argparse
import os
import re
import shutil
import tempfile
from collections import defaultdict

import flatbuffers
import numpy as np
from litert_lm_builder import litertlm_builder
from litert_lm_builder import tflite_schema_py_generated as S

LAYER = re.compile(r"/layer_(\d+)/")
HIDDEN = 1536


def layer_of(name):
    m = LAYER.search(name)
    return int(m.group(1)) if m else None


def _name(t):
    n = t.name
    return n.decode() if isinstance(n, bytes) else (n or "")


def _list(x):
    return [] if x is None else [int(v) for v in x]


def boundaries(g):
    """For each layer L, the residual-stream tensor it hands on: produced by a layer-L operation,
    [..., 1536] wide, and read by an operation outside layer L."""
    names = [_name(t) for t in g.tensors]
    prod = {}
    for i, op in enumerate(g.operators):
        for o in _list(op.outputs):
            prod[o] = i
    out = {}
    for op in g.operators:
        lo = {layer_of(names[o]) for o in _list(op.outputs)} - {None}
        for t in _list(op.inputs):
            if t < 0 or t not in prod:
                continue
            lt = layer_of(names[t])
            if lt is None or lt in lo:
                continue
            shape = _list(g.tensors[t].shape)
            if shape and shape[-1] == HIDDEN and lo and min(lo) == lt + 1:
                out.setdefault(lt, set()).add(t)
    bad = {L: s for L, s in out.items() if len(s) != 1}
    if bad:
        raise SystemExit(f"ambiguous layer outputs: { {L: [names[t] for t in s] for L, s in bad.items()} }")
    return {L: next(iter(s)) for L, s in out.items()}


def prune_subgraph(g, drop):
    names = [_name(t) for t in g.tensors]
    present = {layer_of(n) for n in names} - {None}
    # the prefill graphs run only layers 0-14 (the ones that fill the KV caches); the later
    # layers exist only in decode and verify
    drop = [L for L in drop if L in present]
    if not drop:
        return 0
    b = boundaries(g)
    missing = [L for L in drop if L not in b or L - 1 not in b]
    if missing:
        raise SystemExit(f"no residual boundary found for layers {missing}")
    # layer L's output -> what layer L-1 handed on (following earlier drops)
    repl = {}
    for L in sorted(drop):
        src = b[L - 1]
        repl[b[L]] = repl.get(src, src)
    for op in g.operators:
        ins = _list(op.inputs)
        if any(t in repl for t in ins):
            op.inputs = np.array([repl.get(t, t) for t in ins], np.int32)
    # dead-code elimination back from the subgraph's outputs
    prod = {}
    for i, op in enumerate(g.operators):
        for o in _list(op.outputs):
            prod[o] = i
    live_ops, stack = set(), [t for t in _list(g.outputs) if t in prod]
    seen = set(stack)
    while stack:
        i = prod[stack.pop()]
        if i in live_ops:
            continue
        live_ops.add(i)
        for t in _list(g.operators[i].inputs):
            if t >= 0 and t in prod and t not in seen:
                seen.add(t)
                stack.append(t)
    before = len(g.operators)
    g.operators = [op for i, op in enumerate(g.operators) if i in live_ops]
    left = defaultdict(int)
    for op in g.operators:
        for o in _list(op.outputs):
            L = layer_of(names[o])
            if L in drop:
                left[L] += 1
    if left:
        raise SystemExit(f"layers still needed after the drop: {dict(left)} (they feed a kept layer)")
    return before - len(g.operators)


def prune_tflite(path, drop):
    model = S.ModelT.InitFromPackedBuf(open(path, "rb").read(), 0)
    # only the signature subgraphs (decode, prefill_*, verify); the rest are helper bodies of
    # composite operations, which hold no layers
    sig = sorted({sd.subgraphIndex for sd in model.signatureDefs})
    removed = [prune_subgraph(model.subgraphs[i], drop) for i in sig]
    # helper subgraphs of the deleted composite ops are now unreferenced; LiteRT's GPU delegate
    # would try to compile them as standalone graphs and fail ("SLICE: src has no data"), so the
    # runtime fell back to the CPU. Remove them (and renumber the rest).
    import sys as _sys
    _sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from strip_sigs import strip
    orphans = strip(model, set(), allow_none=True)
    print(f"{orphans} orphaned helper subgraphs removed")
    used = set()
    for g in model.subgraphs:
        for op in g.operators:
            for t in _list(op.inputs) + _list(op.outputs) + _list(op.intermediates):
                if t >= 0:
                    used.add((id(g), t))
        for t in _list(g.inputs) + _list(g.outputs):
            used.add((id(g), t))
    live_buffers = {g.tensors[t].buffer for g in model.subgraphs for (gid, t) in used if gid == id(g)}
    freed = 0
    for bi, buf in enumerate(model.buffers):
        if bi not in live_buffers and buf.data is not None and len(buf.data):
            freed += len(buf.data)
            buf.data = None
    bld = flatbuffers.Builder(1024)
    bld.Finish(model.Pack(bld), file_identifier=b"TFL3")
    open(path, "wb").write(bld.Output())
    return removed, freed


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst", nargs="?")
    ap.add_argument("--drop", default="", help="comma-separated layer numbers")
    ap.add_argument("--list", action="store_true")
    a = ap.parse_args()
    drop = sorted({int(x) for x in a.drop.split(",") if x.strip()})
    dst = os.path.expanduser(a.dst) if a.dst else None
    work = tempfile.mkdtemp(prefix="prune_", dir=os.path.dirname(os.path.abspath(dst or a.src)))
    try:
        toml_path = litertlm_builder.unpack(os.path.expanduser(a.src), work)
        toml = open(toml_path, encoding="utf-8").read()
        dec = re.search(r'data_path = "([^"]*prefill_decode[^"]*)"', toml).group(1)
        path = os.path.join(work, dec)
        if a.list:
            m = S.ModelT.InitFromPackedBuf(open(path, "rb").read(), 0)
            g = m.subgraphs[0]
            size = defaultdict(int)
            for t in g.tensors:
                buf = m.buffers[t.buffer]
                if buf.data is not None and len(buf.data) > 100_000:
                    size[layer_of(_name(t))] += len(buf.data)
            print({k: round(v / 1e6, 1) for k, v in sorted(size.items(), key=lambda x: (x[0] is None, x[0]))})
            return
        if not dst or not drop:
            raise SystemExit("give DST and --drop")
        if min(drop) < 15:
            raise SystemExit("layers 0-14 hold the KV caches that later layers read; only 15-34 can be dropped")
        before = os.path.getsize(path)
        removed, freed = prune_tflite(path, drop)
        print(f"dropped layers {drop}: {removed} operations removed per subgraph, {freed / 1e6:.1f} MB of weights freed; "
              f"decoder {before / 1e6:.1f} -> {os.path.getsize(path) / 1e6:.1f} MB")
        litertlm_builder.pack(toml_path, dst, weights_in_model_graph=True)
        print(f"{dst}: {os.path.getsize(dst) / 1e6:.1f} MB")
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
