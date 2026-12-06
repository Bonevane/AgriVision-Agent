"""Parity with the phone graph's activation quantization: Google's numbers in HF, then also
static INT8 activations around every linear, then also the INT8 K/V cache. Measured as top-1
agreement with LiteRT's own greedy answers, plus greedy text side by side.

    python parity5.py GOOGLE.litertlm HF_DIR
"""
import json
import os
import sys

import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from parity2 import QS, litert  # noqa: E402
from parity3 import common_prefix, greedy  # noqa: E402
from parity4 import MORE_QS, agree  # noqa: E402
from heal import google_parts, put_google, quant_acts, text_model  # noqa: E402


def main():
    gpath, hf_dir = sys.argv[1], sys.argv[2]
    from transformers import AutoModelForCausalLM, AutoTokenizer
    tok = AutoTokenizer.from_pretrained(hf_dir)
    prompts = []
    for q in QS + MORE_QS:
        p = tok.apply_chat_template([{"role": "user", "content": q}], tokenize=False, add_generation_prompt=True)
        prompts.append(p[len(tok.bos_token):] if p.startswith(tok.bos_token) else p)
    refs = litert(gpath, prompts)
    ws, extra = google_parts(gpath, os.path.dirname(os.path.abspath(gpath)))
    norms, emb, acts = extra
    print("act scales:", len(acts[0]), "linears,", len(acts[1]), "kv layers", flush=True)
    model = AutoModelForCausalLM.from_pretrained(hf_dir, dtype=torch.bfloat16, device_map="cuda", use_kernels=False)
    model.eval()
    print("HF original:", agree(model, tok, refs), flush=True)
    put_google(model, ws, (norms, emb))
    print("google, float activations:", agree(model, tok, refs), flush=True)
    hs = quant_acts(model, acts, kv=False)
    print("google + INT8 linear activations:", agree(model, tok, refs), flush=True)
    for h in hs:
        h.remove()
    hs = quant_acts(model, acts, kv=True)
    print("google + INT8 linear activations + INT8 KV:", agree(model, tok, refs), flush=True)
    for i, r in enumerate(refs[:4]):
        g = greedy(model, tok, prompts[i])
        print(f"\n=== {QS[i] if i < len(QS) else MORE_QS[i - len(QS)]}")
        print("litert:", json.dumps(r[1][:150], ensure_ascii=False))
        print("hf+q  :", json.dumps(g[:150], ensure_ascii=False))
        print("common chars:", common_prefix(g, r[1]), flush=True)
    for h in hs:
        h.remove()
    for layer in text_model(model).layers:
        layer.self_attn._kvq = None
    print("only INT8 KV (no linear act quant):", end=" ")
    for L, s in acts[1].items():
        text_model(model).layers[L].self_attn._kvq = s
    print(agree(model, tok, refs), flush=True)
    print("PARITY5_DONE")


if __name__ == "__main__":
    main()
