"""Parity, take 2: rebuild the phone model inside Hugging Face's Gemma 4 code piece by piece
(decoder weights, norms, embeddings) and see which pieces bring HF's scores to LiteRT's.
Prompts use Gemma 4's own chat template; LiteRT gets the same text without <bos> (it adds its
start token), HF is scored with and without <bos>.

    python parity2.py GOOGLE.litertlm HF_DIR
"""
import json
import math
import os
import subprocess
import sys
import tempfile

import numpy as np
import torch

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from google_weights import Decoder, embeddings, floats  # noqa: E402

QS = ["What causes yellow rust on wheat?", "گندم کو پانی کب لگاؤں؟", "Explain in three sentences why the sky is blue."]


def litert(path, prompts):
    out = tempfile.mktemp(suffix=".json", dir=os.path.dirname(os.path.abspath(path)))
    subprocess.run([sys.executable, "-u", __file__, "--litert", path, out, json.dumps(prompts)])
    r = json.load(open(out))
    os.remove(out)
    return r


def _litert_child(path, dst, prompts):
    import litert_lm
    e = litert_lm.Engine(path, backend=litert_lm.Backend.CPU(thread_count=8), max_num_tokens=1024)
    out = []
    for p in prompts:
        s = e.create_session(sampler_config=litert_lm.SamplerConfig(top_k=1, temperature=0.0), max_output_tokens=64)
        s.run_prefill([p])
        txt = "".join(s.run_decode().texts)
        s.close()
        s = e.create_session()
        s.run_prefill([p])
        r = s.run_text_scoring([txt], store_token_lengths=True)
        s.close()
        out.append([p, txt, float(r.scores[0]), int(r.token_lengths[0])])
    json.dump(out, open(dst, "w"), ensure_ascii=False)
    sys.stdout.flush()
    os._exit(0)


@torch.no_grad()
def score(model, tok, refs, bos):
    res = []
    for p, txt, _, _ in refs:
        a = tok(p, add_special_tokens=False).input_ids
        if bos:
            a = [tok.bos_token_id] + a
        b = tok(txt, add_special_tokens=False).input_ids
        ids = torch.tensor([a + b], device=model.device)
        lp = torch.log_softmax(model(ids, use_cache=True).logits.float()[0, len(a) - 1:-1], -1)
        res.append(round(float(lp.gather(1, ids[0, len(a):, None]).sum()), 2))
    return res


def best_scale(hf, g, cands):
    """The candidate c minimising |hf - c*g| (relative), and the corr."""
    hf = hf.astype(np.float32).ravel()
    g = g.astype(np.float32).ravel()
    errs = {c: float(np.linalg.norm(hf - c * g) / np.linalg.norm(hf)) for c in cands}
    c = min(errs, key=errs.get)
    corr = float(np.corrcoef(hf[::31], g[::31])[0, 1])
    return c, errs[c], corr


def main():
    import faulthandler
    faulthandler.enable(file=sys.stdout)
    if sys.argv[1] == "--litert":
        return _litert_child(sys.argv[2], sys.argv[3], json.loads(sys.argv[4]))
    gpath, hf_dir = sys.argv[1], sys.argv[2]
    from transformers import AutoModelForCausalLM, AutoTokenizer
    tok = AutoTokenizer.from_pretrained(hf_dir)
    prompts = []
    for q in QS:
        p = tok.apply_chat_template([{"role": "user", "content": q}], tokenize=False, add_generation_prompt=True)
        prompts.append(p[len(tok.bos_token):] if p.startswith(tok.bos_token) else p)
    print("prompt:", repr(prompts[0]), flush=True)
    refs = litert(gpath, prompts)
    print("litert:", [(round(r[2], 2), r[3]) for r in refs], flush=True)
    for r in refs:
        print("  ", repr(r[1][:100]))

    dec = Decoder(gpath, workdir=os.path.dirname(os.path.abspath(gpath)))
    ws = dec.weights()
    norms, other = floats(dec)
    emb = embeddings(dec)
    dec.close()
    print("norms", len(norms), "unmatched", [c for c, _ in other], "embed scalar", emb["embed_scalar"], flush=True)

    model = AutoModelForCausalLM.from_pretrained(hf_dir, dtype=torch.bfloat16, device_map="cuda", use_kernels=False)
    model.eval()
    sd = dict(model.named_parameters())
    sd.update({k: v for k, v in model.named_buffers() if k not in sd})
    print("tied lm_head:", model.lm_head.weight.data_ptr() == sd["model.language_model.embed_tokens.weight"].data_ptr())

    def put(name, arr):
        p = sd[name]
        p.data.copy_(torch.from_numpy(np.ascontiguousarray(arr, np.float32)).reshape(p.shape).to(p.dtype))

    for bos in (True, False):
        print(f"A  HF bf16 bos={bos}:", score(model, tok, refs, bos), flush=True)

    for k, w in ws.items():
        put(k, w["q"].astype(np.float32) * w["scale"][:, None])
    print("B  + decoder linears:", score(model, tok, refs, True), score(model, tok, refs, False), flush=True)

    conv = {}
    for k, v in norms.items():
        hf = sd[k].detach().float().cpu().numpy()
        e_w = np.linalg.norm(hf - v) / (np.linalg.norm(hf) + 1e-9)
        e_1w = np.linalg.norm(hf - (v - 1)) / (np.linalg.norm(hf) + 1e-9)
        conv[k] = "w" if e_w <= e_1w else "1+w"
        put(k, v)  # Gemma4RMSNorm multiplies by the weight itself
    import collections
    print("norm convention:", collections.Counter(conv.values()),
          {k.split("layers.")[-1]: conv[k] for k in list(conv)[:3]}, flush=True)
    for k in ["model.language_model.layers.0.self_attn.q_norm.weight", "model.language_model.layers.0.self_attn.k_norm.weight",
              "model.language_model.layers.20.input_layernorm.weight", "model.language_model.norm.weight"]:
        print("  ", k.split("language_model.")[1], "google mean", round(float(norms[k].mean()), 4))
    print("layer scalars google:", [round(float(np.ravel(norms[f"model.language_model.layers.{L}.layer_scalar"])[0]), 3) for L in (0, 5, 20, 34)])
    print("C  + norms and layer scalars:", score(model, tok, refs, True), score(model, tok, refs, False), flush=True)

    E = "model.language_model.embed_tokens.weight"
    P = "model.language_model.embed_tokens_per_layer.weight"
    J = "model.language_model.per_layer_model_projection.weight"
    s = emb["embed_scalar"] or 1.0
    c, err, corr = best_scale(sd[E][:20000].detach().float().cpu().numpy(), emb["embed"][:20000],
                              [1.0, s, s / math.sqrt(1536), 1 / math.sqrt(1536)])
    print(f"embed: scale {c:.5f} rel err {err:.3f} corr {corr:.3f}", flush=True)
    put(E, emb["embed"] * c)
    c2, err2, corr2 = best_scale(sd[P][:5000].detach().float().cpu().numpy(), emb["per_layer"][:5000], [1.0, 16.0, 1 / 16.0])
    print(f"per-layer embed: scale {c2} rel err {err2:.3f} corr {corr2:.3f}", flush=True)
    put(P, emb["per_layer"] * c2)
    c3, err3, corr3 = best_scale(sd[J].detach().float().cpu().numpy(), emb["per_layer_model_projection"], [1.0, 1 / math.sqrt(1536)])
    print(f"per-layer projection: scale {c3} rel err {err3:.3f} corr {corr3:.3f}", flush=True)
    put(J, emb["per_layer_model_projection"] * c3)
    print("D  + embeddings (lm_head tied to input table):", score(model, tok, refs, True), score(model, tok, refs, False), flush=True)
    if "lm_head" in emb:
        same = np.abs(emb["lm_head"][:5000] - emb["embed"][:5000]).max()
        print("lm_head table vs embed table max diff (first rows):", float(same))
        model.lm_head.weight = torch.nn.Parameter(torch.from_numpy(emb["lm_head"]).to(torch.bfloat16).cuda(), requires_grad=False)
        print("E  + Google's own output table:", score(model, tok, refs, True), score(model, tok, refs, False), flush=True)
    print("PARITY2_DONE")


if __name__ == "__main__":
    main()
