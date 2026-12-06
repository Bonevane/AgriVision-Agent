"""Which of Google's pieces moves HF away from LiteRT? Add them one at a time (linears, norms,
scalars, embed table, per-layer table, per-layer projection, output table) and measure, on
LiteRT's own greedy answers, how often HF's top-1 token equals LiteRT's next token.

    python parity4.py GOOGLE.litertlm HF_DIR
"""
import os
import sys

import numpy as np
import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from parity2 import QS, litert  # noqa: E402
from heal import google_parts  # noqa: E402

MORE_QS = ["How much urea should I give wheat per acre?", "گندم کی کٹائی کب کریں؟",
           "Write a short poem about rain.", "What is the capital of France and why is it famous?"]


@torch.no_grad()
def agree(model, tok, refs):
    hit = tot = 0
    nll = 0.0
    for p, txt, _, _ in refs:
        a = [tok.bos_token_id] + tok(p, add_special_tokens=False).input_ids
        b = tok(txt, add_special_tokens=False).input_ids
        ids = torch.tensor([a + b], device=model.device)
        lg = model(ids, use_cache=True).logits.float()[0, len(a) - 1:-1]
        tgt = ids[0, len(a):]
        hit += int((lg.argmax(-1) == tgt).sum())
        tot += len(b)
        nll += float(-torch.log_softmax(lg, -1).gather(1, tgt[:, None]).sum())
    return f"top1 {hit / tot:.3f}  nll/tok {nll / tot:.3f}"


def main():
    gpath, hf_dir = sys.argv[1], sys.argv[2]
    from transformers import AutoModelForCausalLM, AutoTokenizer
    tok = AutoTokenizer.from_pretrained(hf_dir)
    prompts = []
    for q in QS + MORE_QS:
        p = tok.apply_chat_template([{"role": "user", "content": q}], tokenize=False, add_generation_prompt=True)
        prompts.append(p[len(tok.bos_token):] if p.startswith(tok.bos_token) else p)
    refs = litert(gpath, prompts)
    ws, (norms, emb) = google_parts(gpath, os.path.dirname(os.path.abspath(gpath)))
    model = AutoModelForCausalLM.from_pretrained(hf_dir, dtype=torch.bfloat16, device_map="cuda", use_kernels=False)
    model.eval()
    sd = dict(model.named_parameters())
    sd.update({k: v for k, v in model.named_buffers() if k not in sd})
    orig = {k: v.detach().clone() for k, v in sd.items()}

    def put(name, arr):
        p = sd[name]
        p.data.copy_(torch.from_numpy(np.ascontiguousarray(arr, np.float32)).reshape(p.shape).to(p.dtype))

    def reset():
        for k, v in orig.items():
            sd[k].data.copy_(v)

    E = "model.language_model.embed_tokens.weight"
    P = "model.language_model.embed_tokens_per_layer.weight"
    J = "model.language_model.per_layer_model_projection.weight"
    lin = lambda: [put(k, w["q"].astype(np.float32) * w["scale"][:, None]) for k, w in ws.items()]  # noqa: E731
    nrm = lambda: [put(k, v) for k, v in norms.items() if "layer_scalar" not in k]  # noqa: E731
    scl = lambda: [put(k, v) for k, v in norms.items() if "layer_scalar" in k]  # noqa: E731
    pieces = {"linears": lin, "norms": nrm, "scalars": scl, "embed": lambda: put(E, emb["embed"]),
              "per_layer": lambda: put(P, emb["per_layer"]), "projection": lambda: put(J, emb["per_layer_model_projection"])}

    print("HF original:", agree(model, tok, refs), flush=True)
    for name, f in pieces.items():  # each piece alone
        reset()
        f()
        print(f"only {name}:", agree(model, tok, refs), flush=True)
    for name in pieces:  # everything except one piece
        reset()
        for n2, f in pieces.items():
            if n2 != name:
                f()
        print(f"all but {name}:", agree(model, tok, refs), flush=True)
    reset()
    for f in pieces.values():
        f()
    print("all:", agree(model, tok, refs), flush=True)
    print("PARITY4_DONE")


if __name__ == "__main__":
    main()
