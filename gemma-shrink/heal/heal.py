"""Heal a depth-pruned Gemma 4 E2B by distillation, on Google's quantization grid.

Teacher: the unpruned model with Google's phone weights (dequantized from the .litertlm).
Student: the same model with --drop layers skipped (the residual passes straight through, as
in prune_layers.py), whose quantized decoder weights in layers --train-from..34 are trained
with fake quantization on Google's fixed per-row scales (straight-through estimator). Norms,
embeddings and everything else stay frozen, so the result is only new integers, written back
with google_weights.Decoder.write and then pruned with prune_layers.py.

    python heal.py --google gemma-4-E2B-it.litertlm --hf gemma-4-E2B-it --drop 29,30,31,32 \
        --data data/ --steps 3000 --out runs/d29-32
"""
import argparse
import json
import math
import os
import random
import sys
import time

import numpy as np
import torch
import torch.nn.functional as F

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from google_weights import Decoder  # noqa: E402


class FakeQuant(torch.autograd.Function):
    @staticmethod
    def forward(ctx, w, scale, lo, hi):
        return torch.clamp(torch.round(w / scale), lo, hi) * scale

    @staticmethod
    def backward(ctx, g):
        return g, None, None, None


class QLinearWeight(torch.nn.Module):
    """Replaces a Linear's weight by fake-quantized latent fp32 weights (fixed scales)."""

    def __init__(self, q, scale, bits):
        super().__init__()
        s = torch.from_numpy(scale).float()[:, None]
        self.latent = torch.nn.Parameter(torch.from_numpy(q.astype(np.float32)) * s)
        self.register_buffer("scale", s)
        self.lo, self.hi = -(1 << (bits - 1)), (1 << (bits - 1)) - 1

    def forward(self):
        return FakeQuant.apply(self.latent, self.scale, self.lo, self.hi)

    def ints(self):
        return torch.clamp(torch.round(self.latent / self.scale), self.lo, self.hi).to(torch.int8).cpu().numpy()


class ActFQ(torch.autograd.Function):
    """Static per-tensor INT8 activation quantization (zero point 0), straight-through."""

    @staticmethod
    def forward(ctx, x, s):
        return (torch.clamp(torch.round(x.float() / s), -128, 127) * s).to(x.dtype)

    @staticmethod
    def backward(ctx, g):
        return g, None


def _module(model, name):
    try:
        return model.get_submodule(name)
    except AttributeError:
        return model.get_submodule(name.replace("model.language_model.", "model."))


_ATTN_PATCHED = False


def _patch_attention():
    """Wrap Gemma 4's attention function so K and V go through the phone's INT8 KV cache
    quantization (module._kvq = (k_scale, v_scale))."""
    global _ATTN_PATCHED
    if _ATTN_PATCHED:
        return
    import transformers.models.gemma4.modeling_gemma4 as mg
    orig = mg.ALL_ATTENTION_FUNCTIONS

    class Proxy:
        def get_interface(self, impl, default):
            f = orig.get_interface(impl, default)

            def g(module, q, k, v, *a, **kw):
                s = getattr(module, "_kvq", None)
                if s is not None:
                    k, v = ActFQ.apply(k, s[0]), ActFQ.apply(v, s[1])
                return f(module, q, k, v, *a, **kw)
            return g

        def __getattr__(self, n):
            return getattr(orig, n)

        def __getitem__(self, k):
            return orig[k]

    mg.ALL_ATTENTION_FUNCTIONS = Proxy()
    _ATTN_PATCHED = True


def quant_acts(model, acts, kv=True):
    """Emulate the phone graph's activation quantization: every linear's input and output
    fake-quantized with Google's static scales, and (kv) the INT8 K/V cache."""
    lin, kvs = acts
    hs = []
    for name, (sx, sy) in lin.items():
        mod = _module(model, name)
        hs.append(mod.register_forward_pre_hook(lambda m, a, sx=sx: (ActFQ.apply(a[0], sx),) + tuple(a[1:])))
        if sy is not None:
            hs.append(mod.register_forward_hook(lambda m, a, out, sy=sy: ActFQ.apply(out, sy)))
    if kv:
        _patch_attention()
        layers = text_model(model).layers
        for L, s in kvs.items():
            layers[L].self_attn._kvq = s
    return hs


def width_units(order, L, keep):
    """The kept feed-forward units of layer L, in their original order."""
    return np.sort(np.asarray(order[f"L{L}"][:keep], np.int64))


def text_model(model):
    lm = model.model.language_model if hasattr(model.model, "language_model") else model.model
    return lm


def load(hf_dir, dtype, device):
    from transformers import AutoModelForCausalLM
    m = AutoModelForCausalLM.from_pretrained(hf_dir, dtype=dtype, device_map=device, use_kernels=False)
    m.eval()
    for p in m.parameters():
        p.requires_grad_(False)
    return m


def put_google(model, ws, extra=None):
    """Load the phone model's numbers into the HF model: the quantized decoder weights [ws],
    and [extra] = (norms and layer scalars, embedding tables[, activation scales]) from
    google_weights.floats / embeddings / act_scales. Gemma 4 uses each norm weight as is, and
    the HF embedding modules apply the same scales Google's graph does, so everything goes in
    unchanged; with activation scales the model also quantizes activations and K/V like the
    phone graph (hooks stay on the modules, so deep copies inherit them)."""
    sd = dict(model.named_parameters())
    sd.update({k: v for k, v in model.named_buffers() if k not in sd})

    def put(name, arr):
        name = name if name in sd else name.replace("model.language_model.", "model.")
        p = sd[name]
        p.data.copy_(torch.from_numpy(np.ascontiguousarray(arr, np.float32)).reshape(p.shape).to(p.dtype))

    for k, w in ws.items():
        put(k, w["q"].astype(np.float32) * w["scale"][:, None])
    if extra is not None:
        norms, emb = extra[:2]
        for k, v in norms.items():
            put(k, v)
        put("model.language_model.embed_tokens.weight", emb["embed"])
        put("model.language_model.embed_tokens_per_layer.weight", emb["per_layer"])
        put("model.language_model.per_layer_model_projection.weight", emb["per_layer_model_projection"])
        if len(extra) > 2 and extra[2] is not None:
            quant_acts(model, extra[2])


def google_parts(path, workdir):
    """(quantized decoder weights, (norms, embeddings, activation scales)) from a .litertlm."""
    from google_weights import act_scales, embeddings, floats
    dec = Decoder(path, workdir=workdir)
    try:
        return dec.weights(), (floats(dec)[0], embeddings(dec), act_scales(dec))
    finally:
        dec.close()


def skip_layers(layers, drop):
    """Dropped layers return their input hidden states unchanged."""
    def hook(mod, args, kwargs, out):
        hs = args[0] if args else kwargs["hidden_states"]
        if isinstance(out, tuple):
            return (hs,) + tuple(out[1:])
        return hs
    hs = []
    for L in drop:
        hs.append(layers[L].register_forward_hook(hook, with_kwargs=True))
    return hs


class Batches:
    """Token streams from jsonl files ({"text": ...}); fixed-length windows, mixed by weight."""

    def __init__(self, tok, data_dir, seq, weights, seed=0, split="train"):
        self.rng = random.Random(seed)
        self.seq = seq
        self.src = {}
        for name, w in weights.items():
            path = os.path.join(data_dir, f"{name}.{split}.jsonl")
            if not os.path.exists(path):
                print("missing", path)
                continue
            docs = [json.loads(l)["text"] for l in open(path, encoding="utf-8")]
            ids = []
            for d in docs:
                # one <bos> per document: chat-templated text already starts with it
                head = [] if d.startswith(tok.bos_token) else [tok.bos_token_id]
                ids.extend(head + tok(d, add_special_tokens=False).input_ids + [tok.eos_token_id or 1])
            self.src[name] = (w, np.array(ids, np.int64))
            print(f"{name}: {len(docs)} docs, {len(ids) / 1e6:.2f} M tokens")
        self.names = list(self.src)
        self.w = [self.src[n][0] for n in self.names]

    def sample(self, bs):
        out, names = [], []
        for _ in range(bs):
            n = self.rng.choices(self.names, self.w)[0]
            ids = self.src[n][1]
            i = self.rng.randrange(0, max(1, len(ids) - self.seq - 1))
            out.append(ids[i:i + self.seq])
            names.append(n)
        return torch.from_numpy(np.stack(out)), names

    def fixed(self, name, n):
        ids = self.src[name][1]
        seq = min(self.seq, len(ids))  # tiny eval sets (e.g. farm_ur) get shorter windows
        step = max(seq, (len(ids) - seq) // max(n, 1))
        return torch.from_numpy(np.stack([ids[i:i + seq] for i in range(0, len(ids) - seq + 1, step)][:n]))


def kl(t_logits, s_logits, temp=1.0):
    t = F.log_softmax(t_logits.float() / temp, -1)
    s = F.log_softmax(s_logits.float() / temp, -1)
    return (t.exp() * (t - s)).sum(-1).mean() * temp * temp


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--google", required=True)
    ap.add_argument("--hf", required=True)
    ap.add_argument("--drop", default="", help="comma-separated layers to skip (none: width pruning only)")
    ap.add_argument("--data", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--train-from", type=int, default=15, help="train quantized weights of layers >= this")
    ap.add_argument("--steps", type=int, default=2000)
    ap.add_argument("--bs", type=int, default=8)
    ap.add_argument("--seq", type=int, default=1024)
    ap.add_argument("--lr", type=float, default=3e-5)
    ap.add_argument("--eval-every", type=int, default=250)
    ap.add_argument("--mix", default="farm_en:2,farm_ur:2,chat_en:2,chat_ur:3,wiki_ur:1,web_en:1")
    ap.add_argument("--width-keep", type=int, default=0, help="keep this many feed-forward units (0: no width pruning)")
    ap.add_argument("--width-layers", default="15-34")
    ap.add_argument("--width-order", help="width_scores.py output")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    drop = sorted(int(x) for x in a.drop.split(",") if x.strip() and x != "none")
    torch.manual_seed(0)
    dev = "cuda"

    t0 = time.time()
    ws, extra = google_parts(a.google, os.path.dirname(os.path.abspath(a.out)))
    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(a.hf)
    model = load(a.hf, torch.bfloat16, dev)
    put_google(model, ws, extra)
    layers = text_model(model).layers
    print(f"loaded in {time.time() - t0:.0f} s; {len(layers)} layers; drop {drop}")

    # student copies of the layers we train; the teacher keeps the originals
    import copy
    train_ids = [L for L in range(a.train_from, len(layers)) if L not in drop]
    student = {L: copy.deepcopy(layers[L]) for L in train_ids}
    qmods, base_q = {}, {}
    worder = np.load(a.width_order) if a.width_keep else None
    wlayers = set(range(*(lambda x: (x[0], x[1] + 1))([int(v) for v in a.width_layers.split("-")]))) if a.width_keep else set()
    if wlayers and min(wlayers) < a.train_from:
        raise SystemExit("--width-layers must lie within the trained layers (>= --train-from)")
    for k, w in ws.items():
        L = int(k.split("layers.")[1].split(".")[0])
        if L not in student:
            continue
        sub = k.split(f"layers.{L}.")[1].rsplit(".weight", 1)[0]
        lin = student[L].get_submodule(sub)
        q, sc = w["q"], w["scale"]
        if L in wlayers and ".mlp." in k:
            K = width_units(worder, L, a.width_keep)
            if "down_proj" in k:
                q = q[:, K]
            else:
                q, sc = q[K], sc[K]
        base_q[k] = q
        qm = QLinearWeight(q, sc, w["bits"]).to(dev)
        qmods[k] = qm
        lin._qw = qm
        del lin.weight
        lin.weight = None

        def fwd(x, lin=lin):
            return F.linear(x, lin._qw().to(x.dtype), lin.bias)
        lin.forward = fwd
    params = [p for m in qmods.values() for p in m.parameters()]
    print(f"training {len(qmods)} weights in layers {train_ids[0]}..{train_ids[-1]}: "
          f"{sum(p.numel() for p in params) / 1e6:.0f} M parameters")

    teacher_layers = {L: layers[L] for L in train_ids}

    def use(student_mode):
        for L in train_ids:
            layers[L] = student[L] if student_mode else teacher_layers[L]

    hooks = []

    def set_mode(student_mode):
        nonlocal hooks
        for h in hooks:
            h.remove()
        hooks = skip_layers(layers, drop) if student_mode else []
        use(student_mode)

    mix = {kv.split(":")[0]: float(kv.split(":")[1]) for kv in a.mix.split(",")}
    data = Batches(tok, a.data, a.seq, mix, seed=1)
    held = Batches(tok, a.data, a.seq, {k: 1 for k in mix}, seed=2, split="eval")
    evals = {n: held.fixed(n, 8) for n in held.names}

    def forward(ids, student_mode):
        set_mode(student_mode)
        return model(input_ids=ids.to(dev), use_cache=True).logits

    @torch.no_grad()
    def evaluate():
        out = {}
        for n, ids in evals.items():
            tot = 0.0
            for i in range(0, len(ids), 2):
                b = ids[i:i + 2]
                t = forward(b, False)
                s = forward(b, True)
                tot += float(kl(t, s)) * len(b)
            out[n] = tot / len(ids)
        return out

    opt = torch.optim.AdamW(params, lr=a.lr, betas=(0.9, 0.95), weight_decay=0.0)
    sched = torch.optim.lr_scheduler.LambdaLR(
        opt, lambda s: min(1.0, (s + 1) / 100) * 0.5 * (1 + math.cos(math.pi * min(s, a.steps) / a.steps)))
    log = open(os.path.join(a.out, "log.jsonl"), "a")
    e = evaluate()
    print("step 0 KL", {k: round(v, 4) for k, v in e.items()}, flush=True)
    log.write(json.dumps({"step": 0, "eval": e}) + "\n")
    best = sum(e.values())
    t = time.time()
    for step in range(1, a.steps + 1):
        ids, _ = data.sample(a.bs)
        with torch.no_grad():
            tl = forward(ids, False)
        for p in params:
            p.requires_grad_(True)
        sl = forward(ids, True)
        loss = kl(tl, sl)
        loss.backward()
        torch.nn.utils.clip_grad_norm_(params, 1.0)
        opt.step()
        sched.step()
        opt.zero_grad(set_to_none=True)
        if step % 20 == 0:
            print(f"step {step} loss {loss.item():.4f} lr {sched.get_last_lr()[0]:.2e} "
                  f"{(time.time() - t) / 20:.2f} s/step", flush=True)
            t = time.time()
        if step % a.eval_every == 0 or step == a.steps:
            e = evaluate()
            flips = sum(int((m.ints() != base_q[k]).sum()) for k, m in qmods.items())
            print(f"step {step} KL", {k: round(v, 4) for k, v in e.items()}, f"ints changed {flips}", flush=True)
            log.write(json.dumps({"step": step, "eval": e, "flips": flips}) + "\n")
            log.flush()
            if sum(e.values()) < best:
                best = sum(e.values())
                torch.save({k: torch.from_numpy(m.ints()) for k, m in qmods.items()}, os.path.join(a.out, "ints.pt"))
                print("saved", flush=True)
    json.dump({"drop": drop, "train_from": a.train_from, "best_eval_sum": best, "width_keep": a.width_keep,
               "width_layers": a.width_layers, "width_order": a.width_order}, open(os.path.join(a.out, "meta.json"), "w"))


if __name__ == "__main__":
    main()
