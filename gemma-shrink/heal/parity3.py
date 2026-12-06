"""Parity by generation: does HF's Gemma 4 with every number from Google's file write the same
greedy text as LiteRT? (Scoring comparisons depend on how each side tokenizes and wraps the
prompt; identical greedy text does not.) Also tries LiteRT with the raw question in case its
session applies the chat template itself.

    python parity3.py GOOGLE.litertlm HF_DIR
"""
import json
import os
import sys

import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from parity2 import QS, litert  # noqa: E402
from heal import google_parts, put_google  # noqa: E402


@torch.no_grad()
def greedy(model, tok, prompt, n=48):
    ids = torch.tensor([[tok.bos_token_id] + tok(prompt, add_special_tokens=False).input_ids], device=model.device)
    out = model.generate(ids, max_new_tokens=n, do_sample=False)
    return tok.decode(out[0, ids.shape[1]:], skip_special_tokens=False)


def common_prefix(a, b):
    n = 0
    for x, y in zip(a, b):
        if x != y:
            break
        n += 1
    return n


def main():
    gpath, hf_dir = sys.argv[1], sys.argv[2]
    from transformers import AutoModelForCausalLM, AutoTokenizer
    tok = AutoTokenizer.from_pretrained(hf_dir)
    prompts = []
    for q in QS:
        p = tok.apply_chat_template([{"role": "user", "content": q}], tokenize=False, add_generation_prompt=True)
        prompts.append(p[len(tok.bos_token):] if p.startswith(tok.bos_token) else p)
    lt_tmpl = litert(gpath, prompts)
    lt_raw = litert(gpath, QS)
    model = AutoModelForCausalLM.from_pretrained(hf_dir, dtype=torch.bfloat16, device_map="cuda", use_kernels=False)
    model.eval()
    hf_orig = [greedy(model, tok, p) for p in prompts]
    ws, extra = google_parts(gpath, os.path.dirname(os.path.abspath(gpath)))
    put_google(model, ws, extra)
    hf_g = [greedy(model, tok, p) for p in prompts]
    for i, q in enumerate(QS):
        print(f"\n=== {q}")
        for name, t in (("litert templated", lt_tmpl[i][1]), ("litert raw q    ", lt_raw[i][1]),
                        ("hf google       ", hf_g[i]), ("hf original     ", hf_orig[i])):
            print(f"{name}: {json.dumps(t[:150], ensure_ascii=False)}")
        print("common chars hf-google vs litert templated:", common_prefix(hf_g[i], lt_tmpl[i][1]),
              "| vs litert raw:", common_prefix(hf_g[i], lt_raw[i][1]),
              "| hf-original vs litert templated:", common_prefix(hf_orig[i], lt_tmpl[i][1]), flush=True)
    print("PARITY3_DONE")


if __name__ == "__main__":
    main()
