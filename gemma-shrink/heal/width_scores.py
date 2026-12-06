"""Rank the feed-forward units of each layer by how much they contribute (Minitron-style
activation importance), on the phone model's own numbers (Google's weights, INT8 activation
emulation) and the distillation data: score = mean |gelu(gate) * up| over tokens * L2 norm of
the unit's column in the down projection. Writes an .npz {"L<n>": unit indices, most important
first} for width_prune.py --order and heal.py --width-order.

    python width_scores.py --google G.litertlm --hf HF_DIR --data data --out width_order.npz
"""
import argparse
import os
import sys

import numpy as np
import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from heal import Batches, google_parts, load, put_google, text_model  # noqa: E402


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--google", required=True)
    ap.add_argument("--hf", required=True)
    ap.add_argument("--data", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--layers", default="15-34")
    ap.add_argument("--batches", type=int, default=64)
    ap.add_argument("--bs", type=int, default=4)
    ap.add_argument("--seq", type=int, default=1024)
    ap.add_argument("--mix", default="farm_en:2,farm_ur:2,chat_en:2,chat_ur:3,wiki_ur:1,web_en:1")
    a = ap.parse_args()
    lo, hi = (int(x) for x in a.layers.split("-"))
    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(a.hf)
    ws, extra = google_parts(a.google, os.path.dirname(os.path.abspath(a.out)))
    model = load(a.hf, torch.bfloat16, "cuda")
    put_google(model, ws, extra)
    layers = text_model(model).layers
    acc = {}

    def hook(L):
        def f(mod, args):
            x = args[0].detach().float().abs()
            s = x.reshape(-1, x.shape[-1]).sum(0)
            acc[L] = acc.get(L, 0) + s
        return f

    hs = [layers[L].mlp.down_proj.register_forward_pre_hook(hook(L)) for L in range(lo, hi + 1)]
    mix = {kv.split(":")[0]: float(kv.split(":")[1]) for kv in a.mix.split(",")}
    data = Batches(tok, a.data, a.seq, mix, seed=7)
    with torch.no_grad():
        for i in range(a.batches):
            ids, _ = data.sample(a.bs)
            model(input_ids=ids.cuda(), use_cache=True)
    for h in hs:
        h.remove()
    out = {}
    for L in range(lo, hi + 1):
        w = layers[L].mlp.down_proj.weight.detach().float()  # [hidden, F]
        score = (acc[L] / (a.batches * a.bs * a.seq)) * w.norm(dim=0)
        order = torch.argsort(score, descending=True).cpu().numpy()
        out[f"L{L}"] = order
        s = score.sort(descending=True).values
        cum = (s.cumsum(0) / s.sum()).cpu().numpy()
        print(f"layer {L}: units for 50/75/90% of score: {np.searchsorted(cum, 0.5)}/{np.searchsorted(cum, 0.75)}/"
              f"{np.searchsorted(cum, 0.9)} of {len(s)}", flush=True)
    np.savez(a.out, **out)
    print("WIDTH_DONE", a.out)


if __name__ == "__main__":
    main()
