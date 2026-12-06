"""Step 0 of healing: does Hugging Face's Gemma 4 code, with Google's phone weights put in,
compute what the phone computes? Prints, per tensor, how Google's integers relate to the HF
bf16 checkpoint, then the log-likelihood of LiteRT's own greedy answers under three models:
HF bf16, HF with Google's dequantized weights, and LiteRT itself. Also checks that writing the
integers back unchanged gives a file that scores the same.

    python parity.py GOOGLE.litertlm HF_DIR
"""
import sys
import time

import numpy as np
import torch

sys.path.insert(0, __import__("os").path.dirname(__file__))
from google_weights import Decoder  # noqa: E402

PROMPTS = [
    "<start_of_turn>user\nWhat causes yellow rust on wheat?<end_of_turn>\n<start_of_turn>model\n",
    "<start_of_turn>user\nگندم کو پانی کب لگاؤں؟<end_of_turn>\n<start_of_turn>model\n",
    "<start_of_turn>user\nExplain in three sentences why the sky is blue.<end_of_turn>\n<start_of_turn>model\n",
]


def litert_refs(path):
    """Runs in a child process: the LiteRT runtime can take its process down when it exits."""
    import json, os, subprocess, tempfile
    out = tempfile.mktemp(suffix=".json", dir=os.path.dirname(os.path.abspath(path)))
    r = subprocess.run([sys.executable, "-u", __file__, "--litert", path, out])
    if not os.path.exists(out):
        raise SystemExit(f"litert child failed with {r.returncode}")
    res = [tuple(x) for x in json.load(open(out))]
    os.remove(out)
    return res


def _litert_child(path, dst):
    import json
    import litert_lm
    e = litert_lm.Engine(path, backend=litert_lm.Backend.CPU(thread_count=8), max_num_tokens=1024)
    out = []
    for p in PROMPTS:
        s = e.create_session(sampler_config=litert_lm.SamplerConfig(top_k=1, temperature=0.0), max_output_tokens=64)
        s.run_prefill([p])
        txt = "".join(s.run_decode().texts)
        s.close()
        s = e.create_session()
        s.run_prefill([p])
        r = s.run_text_scoring([txt], store_token_lengths=True)
        s.close()
        out.append((p, txt, float(r.scores[0]), int(r.token_lengths[0])))
    json.dump(out, open(dst, "w"), ensure_ascii=False)
    sys.stdout.flush()
    __import__("os")._exit(0)


def hf_score(model, tok, refs):
    res = []
    for p, txt, _, _ in refs:
        a = tok(p, return_tensors="pt", add_special_tokens=True).input_ids
        b = tok(txt, return_tensors="pt", add_special_tokens=False).input_ids
        ids = torch.cat([a, b], 1).to(model.device)
        with torch.no_grad():
            lp = torch.log_softmax(model(ids).logits.float()[0, a.shape[1] - 1:-1], -1)
        res.append((float(lp.gather(1, ids[0, a.shape[1]:, None]).sum()), b.shape[1]))
    return res


def main():
    import faulthandler
    faulthandler.enable(file=sys.stdout)
    if sys.argv[1] == "--litert":
        return _litert_child(sys.argv[2], sys.argv[3])
    gpath, hf_dir = sys.argv[1], sys.argv[2]
    t = time.time()
    dec = Decoder(gpath, workdir="/scratch/" + __import__("os").environ["USER"])
    ws = dec.weights()
    print(f"{len(ws)} quantized decoder weights, {time.time() - t:.0f} s")

    from safetensors import safe_open
    f = safe_open(f"{hf_dir}/model.safetensors", "pt")
    print("| weight | bits | corr(HF, Google) | rel err | ints equal to round(HF/scale) |")
    for k in sorted(ws, key=lambda k: (int(k.split('.')[3]), k)):
        w = ws[k]
        hf = f.get_tensor(k).float().numpy()
        dq = w["q"].astype(np.float32) * w["scale"][:, None]
        c = np.corrcoef(hf.ravel()[::97], dq.ravel()[::97])[0, 1]
        rel = np.linalg.norm(hf - dq) / np.linalg.norm(hf)
        lim = (1 << (w["bits"] - 1))
        eq = (np.clip(np.round(hf / w["scale"][:, None]), -lim, lim - 1) == w["q"]).mean()
        L = int(k.split(".")[3])
        if L in (0, 14) and "q_proj" in k:
            print(f"| {k.split('layers.')[1]} | {w['bits']} | {c:.3f} | {rel:.3f} | {eq:.3f} |")

    refs = litert_refs(gpath)
    print("litert:", [(round(s, 2), n) for _, _, s, n in refs])
    for p, txt, _, _ in refs:
        print(repr(txt[:120]))

    try:
        _hf_part(gpath, hf_dir, dec, ws, refs)
    except BaseException:
        import traceback
        traceback.print_exc(file=sys.stdout)
        sys.stdout.flush()
        raise


def _hf_part(gpath, hf_dir, dec, ws, refs):
    from transformers import AutoModelForCausalLM, AutoTokenizer
    print("loading tokenizer", flush=True)
    tok = AutoTokenizer.from_pretrained(hf_dir)
    print("loading model", flush=True)
    model = AutoModelForCausalLM.from_pretrained(hf_dir, dtype=torch.bfloat16, device_map="cuda", use_kernels=False)
    model.eval()
    print("loaded", type(model).__name__, torch.cuda.memory_allocated() // 2**20, "MiB", flush=True)
    print("hf bf16->fp32:", [(round(s, 2), n) for s, n in hf_score(model, tok, refs)])
    sd = dict(model.named_parameters())
    for k, w in ws.items():
        name = k if k in sd else k.replace("model.language_model.", "model.")
        sd[name].data.copy_(torch.from_numpy(w["q"].astype(np.float32) * w["scale"][:, None]).to(sd[name].dtype))
    print("hf + google weights:", [(round(s, 2), n) for s, n in hf_score(model, tok, refs)])

    # round trip: write the same integers back, score with litert again
    out = "/scratch/" + __import__("os").environ["USER"] + "/gshrink/roundtrip.litertlm"
    dec.write({k: w["q"] for k, w in ws.items()}, out)
    print("roundtrip litert:", [(round(s, 2), n) for _, _, s, n in litert_refs(out)])
    dec.close()


if __name__ == "__main__":
    main()
