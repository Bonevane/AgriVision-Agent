"""Remove signatures the app never runs from a .litertlm's decoder (e.g. `verify`, used only by
speculative decoding, and the 1,024-token prefill when the 128-token one is kept), together
with the subgraphs only they reach, and optionally whole sections (the `mtp_drafter`). The
kept graphs are unchanged; only subgraph indices are renumbered. Whether the runtime then
reserves less memory is for the phone benchmark (mobile-app/tool/gemma_bench.sh) to say.

    ~/models/litert-venv/bin/python -I gemma-shrink/strip_sigs.py \\
        ~/models/gemma4/gemma-4-E2B-it-trim-text.litertlm ~/models/gemma4/trim-text-nov.litertlm \\
        --drop-sigs verify --drop-sections mtp_drafter
"""
import argparse
import os
import re
import shutil
import tempfile

import flatbuffers
from litert_lm_builder import litertlm_builder
from litert_lm_builder import tflite_schema_py_generated as S


def _opts(op):
    return [o for o in (op.builtinOptions, getattr(op, "builtinOptions2", None)) if o is not None]


def _sub_refs(o):
    return [k for k in vars(o) if k.endswith("SubgraphIndex")]


def strip(model, drop_sigs, allow_none=False):
    """Remove the signatures in drop_sigs and every subgraph no kept signature reaches (also
    the orphans left when prune_layers.py deletes composite ops: the GPU delegate would
    otherwise try to compile those helper bodies on their own and refuse the model)."""
    sigs = [s for s in model.signatureDefs if (s.signatureKey.decode() if isinstance(s.signatureKey, bytes) else s.signatureKey) not in drop_sigs]
    if len(sigs) == len(model.signatureDefs) and not allow_none:
        raise SystemExit(f"none of {drop_sigs} found")
    # subgraphs reachable from the kept signatures
    keep, todo = set(), [s.subgraphIndex for s in sigs]
    while todo:
        i = todo.pop()
        if i in keep:
            continue
        keep.add(i)
        for op in model.subgraphs[i].operators or []:
            for o in _opts(op):
                todo.extend(getattr(o, k) for k in _sub_refs(o) if getattr(o, k) is not None)
    order = sorted(keep)
    new = {old: n for n, old in enumerate(order)}
    for i in order:
        for op in model.subgraphs[i].operators or []:
            for o in _opts(op):
                for k in _sub_refs(o):
                    if getattr(o, k) is not None:
                        setattr(o, k, new[getattr(o, k)])
    removed = len(model.subgraphs) - len(order)
    model.subgraphs = [model.subgraphs[i] for i in order]
    for s in sigs:
        s.subgraphIndex = new[s.subgraphIndex]
    model.signatureDefs = sigs
    return removed


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst")
    ap.add_argument("--drop-sigs", default="", help="comma list, e.g. verify,prefill_1024")
    ap.add_argument("--drop-sections", default="", help="comma list of model_type words, e.g. mtp_drafter")
    a = ap.parse_args()
    drop_sigs = {s for s in a.drop_sigs.split(",") if s}
    drop_secs = [s for s in a.drop_sections.split(",") if s]
    work = tempfile.mkdtemp(prefix="strip_", dir=os.path.dirname(os.path.abspath(a.dst)))
    try:
        toml = litertlm_builder.unpack(a.src, work)
        t = open(toml, encoding="utf-8").read()
        if drop_sigs:
            dec = os.path.join(work, re.search(r'data_path = "([^"]*prefill_decode[^"]*)"', t).group(1))
            m = S.ModelT.InitFromPackedBuf(open(dec, "rb").read(), 0)
            before = [(s.signatureKey, s.subgraphIndex) for s in m.signatureDefs]
            n = strip(m, drop_sigs)
            b = flatbuffers.Builder(1024)
            b.Finish(m.Pack(b), file_identifier=b"TFL3")
            open(dec, "wb").write(b.Output())
            print("signatures", before, "->", [(s.signatureKey, s.subgraphIndex) for s in m.signatureDefs],
                  f"({n} subgraphs removed)")
        if drop_secs:
            head, *secs = re.split(r"(?m)^\[\[section\]\]\n", t)
            kept = [s for s in secs if not any(f'model_type = "{w}"' in s for w in drop_secs)]
            print("sections", len(secs), "->", len(kept))
            open(toml, "w", encoding="utf-8").write(head + "".join("[[section]]\n" + s for s in kept))
        litertlm_builder.pack(toml, a.dst, weights_in_model_graph=True)
        print(a.dst, round(os.path.getsize(a.dst) / 1e6, 1), "MB")
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
