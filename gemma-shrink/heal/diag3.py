"""Which piece of Google's numbers doesn't fit HF's Gemma 4 code? Start from HF's own weights and
swap in one layer's Google parameters at a time (all / linears only / norms+scalar only), scoring
LiteRT's own answers each time; and compare Google's norms with HF's.

    python diag3.py GOOGLE.litertlm HF_DIR
"""
import os
import sys

import numpy as np
import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from parity2 import QS, litert, score  # noqa: E402
from heal import google_parts  # noqa: E402


def main():
    import faulthandler
    faulthandler.enable(file=sys.stdout)
    gpath, hf_dir = sys.argv[1], sys.argv[2]
    from transformers import AutoModelForCausalLM, AutoTokenizer
    tok = AutoTokenizer.from_pretrained(hf_dir)
    prompts = []
    for q in QS:
        p = tok.apply_chat_template([{"role": "user", "content": q}], tokenize=False, add_generation_prompt=True)
        prompts.append(p[len(tok.bos_token):] if p.startswith(tok.bos_token) else p)
    refs = litert(gpath, prompts)
    print("litert:", [round(r[2], 2) for r in refs], flush=True)
    ws, (norms, emb) = google_parts(gpath, os.path.dirname(os.path.abspath(gpath)))
    model = AutoModelForCausalLM.from_pretrained(hf_dir, dtype=torch.bfloat16, device_map="cuda", use_kernels=False)
    model.eval()
    sd = dict(model.named_parameters())
    sd.update({k: v for k, v in model.named_buffers() if k not in sd})
    orig = {k: v.detach().clone() for k, v in sd.items() if "layers." in k}

    print("\n| param | hf mean | hf std | google mean | google std | corr | median g/hf |")
    for L in (0, 4, 14, 15, 20, 34):
        for k in sorted(n for n in norms if f"layers.{L}." in n):
            hf = sd[k].detach().float().cpu().numpy().ravel()
            g = np.ravel(norms[k]).astype(np.float32)
            g = np.broadcast_to(g, hf.shape) if g.size == 1 and hf.size > 1 else g
            corr = float(np.corrcoef(hf, g)[0, 1]) if hf.size > 1 and hf.std() > 0 and g.std() > 0 else float("nan")
            ratio = float(np.median(g / np.where(np.abs(hf) > 1e-6, hf, np.nan)[~np.isnan(np.where(np.abs(hf) > 1e-6, hf, np.nan))])) if hf.size else 0
            print(f"| {k.split('layers.')[1]} | {hf.mean():.4f} | {hf.std():.4f} | {g.mean():.4f} | {g.std():.4f} | {corr:.3f} | {ratio:.3f} |")
    print(flush=True)

    def put(name, arr):
        p = sd[name]
        p.data.copy_(torch.from_numpy(np.ascontiguousarray(arr, np.float32)).reshape(p.shape).to(p.dtype))

    def reset():
        for k, v in orig.items():
            sd[k].data.copy_(v)

    base = score(model, tok, refs, True)
    print("HF bf16:", base, flush=True)
    for L in (0, 4, 10, 14, 15, 20, 30, 34):
        lin = {k: w for k, w in ws.items() if f"layers.{L}." in k}
        nrm = {k: v for k, v in norms.items() if f"layers.{L}." in k}
        res = {}
        for name, parts in (("all", (lin, nrm)), ("linears", (lin, {})), ("norms+scalar", ({}, nrm))):
            reset()
            for k, w in parts[0].items():
                put(k, w["q"].astype(np.float32) * w["scale"][:, None])
            for k, v in parts[1].items():
                put(k, v)
            res[name] = score(model, tok, refs, True)
        print(f"layer {L}:", res, flush=True)
    reset()
    # each norm kind alone in layer 20
    for kind in ("input_layernorm", "post_attention_layernorm", "pre_feedforward_layernorm", "post_feedforward_layernorm",
                 "post_per_layer_input_norm", "q_norm", "layer_scalar"):
        reset()
        for k, v in norms.items():
            if "layers.20." in k and kind in k:
                put(k, v)
        print(f"layer 20 only {kind}:", score(model, tok, refs, True), flush=True)
    print("DIAG3_DONE")


if __name__ == "__main__":
    main()
