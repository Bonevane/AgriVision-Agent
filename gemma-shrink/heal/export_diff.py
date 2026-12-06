"""Only the integers heal.py changed, small enough to move: {hf_name: (flat index int32,
new value int8)} in a compressed .npz, against Google's original weights. apply_diff.py writes
them into any .litertlm with the same decoder weights (the vocabulary-trimmed files too).

    python export_diff.py GOOGLE.litertlm runs/d29-32/ints.pt runs/d29-32/diff.npz
"""
import os
import sys

import numpy as np
import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from google_weights import Decoder  # noqa: E402


def main():
    import argparse
    ap = argparse.ArgumentParser()
    ap.add_argument("google")
    ap.add_argument("ints")
    ap.add_argument("dst")
    ap.add_argument("--width-order")
    ap.add_argument("--width-keep", type=int, default=0)
    ap.add_argument("--width-layers", default="15-34")
    a = ap.parse_args()
    gpath, ints_path, dst = a.google, a.ints, a.dst
    lo, hi = (int(v) for v in a.width_layers.split("-"))
    order = np.load(a.width_order) if a.width_keep else None
    dec = Decoder(gpath, workdir=os.path.dirname(os.path.abspath(dst)))
    try:
        ws = dec.weights()
    finally:
        dec.close()
    ints = torch.load(ints_path)
    out, n = {}, 0
    for k, q in ints.items():
        q = q.numpy().reshape(-1)
        old = ws[k]["q"]
        L = int(k.split("layers.")[1].split(".")[0])
        if order is not None and ".mlp." in k and lo <= L <= hi:
            K = np.sort(np.asarray(order[f"L{L}"][:a.width_keep], np.int64))
            old = old[:, K] if "down_proj" in k else old[K]
        old = old.reshape(-1)
        assert old.shape == q.shape, (k, old.shape, q.shape)
        idx = np.nonzero(q != old)[0].astype(np.int32)
        out[k + "|idx"] = idx
        out[k + "|val"] = q[idx].astype(np.int8)
        n += len(idx)
    np.savez_compressed(dst, **out)
    print(f"{len(ints)} weights, {n} integers changed, {os.path.getsize(dst) / 1e6:.1f} MB -> {dst}")


if __name__ == "__main__":
    main()
