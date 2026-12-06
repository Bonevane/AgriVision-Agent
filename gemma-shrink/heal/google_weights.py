"""Google's quantized decoder weights from a .litertlm, as integers + per-row scales, mapped to
the Hugging Face Gemma 4 parameter names; and the reverse (write integers back).

Every big decoder weight in Google's file is symmetric per-output-row quantization (zero point
0): INT4 attention and early MLPs, INT2 MLPs in layers 15-34, INT8 per-layer-embedding gate and
projection. Retraining on that exact grid (fixed scales) lets the result go back losslessly.
"""
import os
import re
import shutil
import tempfile

import numpy as np
from litert_lm_builder import litertlm_builder
from litert_lm_builder import tflite_schema_py_generated as S

HF = "model.language_model.layers.{L}."
# tflite op name (inside layer_N) -> HF parameter name (gating_einsum1/2 resolved by check)
OPS = {
    "q_einsum": "self_attn.q_proj.weight",
    "k_einsum": "self_attn.k_proj.weight",
    "v_einsum": "self_attn.v_proj.weight",
    "attn_vec_einsum": "self_attn.o_proj.weight",
    "gating_einsum1": "mlp.gate_proj.weight",
    "gating_einsum2": "mlp.up_proj.weight",
    "/linear/": "mlp.down_proj.weight",
    "per_layer_embedding_gate": "per_layer_input_gate.weight",
    "per_layer_embedding_projection": "per_layer_projection.weight",
}
BITS = {S.TensorType.INT2: 2, S.TensorType.INT4: 4, S.TensorType.INT8: 8}


def _name(t):
    n = t.name
    return n.decode() if isinstance(n, bytes) else (n or "")


def unpack(raw, bits, n):
    """Packed signed integers, lowest bits first."""
    b = np.frombuffer(raw, np.uint8)
    if bits == 8:
        return b.view(np.int8)[:n].astype(np.int8)
    per = 8 // bits
    mask = (1 << bits) - 1
    v = np.stack([(b >> (bits * i)) & mask for i in range(per)], 1).reshape(-1)[:n].astype(np.int16)
    v[v >= (1 << (bits - 1))] -= 1 << bits
    return v.astype(np.int8)


def pack(q, bits):
    q = np.asarray(q, np.int16).reshape(-1)
    if bits == 8:
        return q.astype(np.int8).view(np.uint8).tobytes()
    per = 8 // bits
    mask = (1 << bits) - 1
    pad = (-len(q)) % per
    u = (np.concatenate([q, np.zeros(pad, np.int16)]) & mask).astype(np.uint8).reshape(-1, per)
    out = np.zeros(len(u), np.uint8)
    for i in range(per):
        out |= u[:, i] << (bits * i)
    return out.tobytes()


class Decoder:
    """The prefill/decode tflite of a .litertlm, unpacked into a temp dir."""

    def __init__(self, litertlm, workdir=None):
        self.work = tempfile.mkdtemp(prefix="gw_", dir=workdir)
        self.toml = litertlm_builder.unpack(os.path.expanduser(litertlm), self.work)
        t = open(self.toml, encoding="utf-8").read()
        self.path = os.path.join(self.work, re.search(r'data_path = "([^"]*prefill_decode[^"]*)"', t).group(1))
        self.model = S.ModelT.InitFromPackedBuf(open(self.path, "rb").read(), 0)

    def close(self):
        shutil.rmtree(self.work, ignore_errors=True)

    def weights(self):
        """{hf_name: (tensor index list, bits, int8 array [out,in], scales [out])}, from subgraph 0;
        the same buffers are shared by every signature."""
        g = self.model.subgraphs[0]
        out = {}
        for i, t in enumerate(g.tensors):
            if t.type not in BITS:
                continue
            n = _name(t)
            m = re.search(r"/layer_(\d+)/", n)
            if not m:
                continue
            op = next((k for k in OPS if k in n), None)
            if op is None:
                continue
            key = HF.format(L=m.group(1)) + OPS[op]
            buf = self.model.buffers[t.buffer]
            if buf.data is None or not len(buf.data):
                continue
            shape = tuple(int(x) for x in t.shape)
            q = unpack(bytes(buf.data), BITS[t.type], int(np.prod(shape))).reshape(shape)
            sc = np.asarray(t.quantization.scale, np.float32)
            out[key] = dict(buffer=t.buffer, bits=BITS[t.type], q=q, scale=sc)
        return out

    def write(self, ints, dst):
        """Replace the integer weights {hf_name: int array} (same scales) and pack to dst."""
        ws = self.weights()
        for k, q in ints.items():
            w = ws[k]
            assert q.shape == w["q"].shape, (k, q.shape, w["q"].shape)
            lo, hi = -(1 << (w["bits"] - 1)), (1 << (w["bits"] - 1)) - 1
            assert q.min() >= lo and q.max() <= hi, (k, q.min(), q.max())
            self.model.buffers[w["buffer"]].data = np.frombuffer(pack(q, w["bits"]), np.uint8)
        import flatbuffers
        b = flatbuffers.Builder(1024)
        b.Finish(self.model.Pack(b), file_identifier=b"TFL3")
        open(self.path, "wb").write(b.Output())
        litertlm_builder.pack(self.toml, dst, weights_in_model_graph=True)


# ---------------------------------------------------------------------------------------------
# Everything else the phone model runs: norms, embeddings, per-layer embeddings, projection.

NORMS = {
    "pre_attention_norm": "input_layernorm.weight",
    "post_attention_norm": "post_attention_layernorm.weight",
    "pre_ffw_norm": "pre_feedforward_layernorm.weight",
    "post_ffw_norm": "post_feedforward_layernorm.weight",
    "post_per_layer_input_norm": "post_per_layer_input_norm.weight",
    "query_norm": "self_attn.q_norm.weight",
    "key_norm": "self_attn.k_norm.weight",
}
PFX = "model.language_model."


def _consumers(g):
    cons = {}
    for op in g.operators:
        outn = _name(g.tensors[int(op.outputs[0])])
        for t in (op.inputs if op.inputs is not None else []):
            cons.setdefault(int(t), []).append(outn)
    return cons


def _float(m, t):
    return np.frombuffer(bytes(m.buffers[t.buffer].data), np.float32).reshape([int(x) for x in t.shape] or [1])


def _section(dec, kind):
    t = open(dec.toml, encoding="utf-8").read()
    p = re.search(r'model_type = "%s"\s*\nsection_type = "TFLiteModel"\s*\ndata_path = "([^"]+)"' % kind, t).group(1)
    return S.ModelT.InitFromPackedBuf(open(os.path.join(dec.work, p), "rb").read(), 0)


def _deq(m, t):
    q = unpack(bytes(m.buffers[t.buffer].data), BITS[t.type], int(np.prod(t.shape))).reshape([int(x) for x in t.shape])
    return q.astype(np.float32) * np.asarray(t.quantization.scale, np.float32)[:, None]


def floats(dec):
    """{hf_name: float32 array} for the norms and layer scalars. Gemma 4's RMSNorm multiplies by
    the weight itself (no 1 + w), so these go into the HF model unchanged."""
    m, g = dec.model, dec.model.subgraphs[0]
    prod = {int(o) for op in g.operators for o in op.outputs}
    cons = _consumers(g)
    out, other = {}, []
    for i, t in enumerate(g.tensors):
        b = m.buffers[t.buffer]
        if t.type != S.TensorType.FLOAT32 or b.data is None or not len(b.data) or i in prod:
            continue
        for c in cons.get(i, []):
            if "_maybe_apply_skip_scale" in c and len(b.data) == 4:
                L = re.search(r"/layer_(\d+)/", c)
                out[f"{PFX}layers.{L.group(1)}.layer_scalar"] = _float(m, t)
                continue
            L = re.search(r"/layer_(\d+)/", c)
            key = next((k for k in NORMS if f"/{k}/" in c or c.endswith(k)), None)
            if L and key:
                out[f"{PFX}layers.{L.group(1)}.{NORMS[key]}"] = _float(m, t)
            elif not L and "per_layer_embedding_projection_norm" in c:
                out[f"{PFX}per_layer_projection_norm.weight"] = _float(m, t)
            elif not L and len(b.data) == 6144 and c.startswith("StatefulPartitionedCall"):
                out[f"{PFX}norm.weight"] = _float(m, t)
            elif not L and len(b.data) in (1024, 6144):
                other.append((c, _float(m, t)))
    return out, other


def embeddings(dec):
    """Dequantized embedder table (with its scalar multiplier), per-layer tables concatenated
    in order, the output table and the per-layer projection."""
    out = {}
    em = _section(dec, "embedder")
    g = em.subgraphs[0]
    scalar = None
    for t in g.tensors:
        if t.type in BITS:
            out["embed"] = _deq(em, t)
        elif t.type == S.TensorType.FLOAT32 and em.buffers[t.buffer].data is not None and len(em.buffers[t.buffer].data) == 4:
            scalar = float(_float(em, t)[0])
    out["embed_scalar"] = scalar
    pe = _section(dec, "per_layer_embedder")
    tabs = []
    for t in pe.subgraphs[0].tensors:
        if t.type in BITS:
            n = _name(t)
            k = int(re.search(r"composite(\d*)$", n).group(1) or 0)
            tabs.append((k, t))
    out["per_layer"] = np.concatenate([_deq(pe, t) for _, t in sorted(tabs, key=lambda x: x[0])], 1)
    m, g = dec.model, dec.model.subgraphs[0]
    for t in g.tensors:
        n = _name(t)
        if t.type in BITS and m.buffers[t.buffer].data is not None and len(m.buffers[t.buffer].data):
            if "decode_softmax" in n and "embedder.decode" in n:
                out["lm_head"] = _deq(m, t)
            elif "per_layer_model_projection" in n:
                out["per_layer_model_projection"] = _deq(m, t)
    return out


def act_scales(dec):
    """The phone graph quantizes activations too (static per-tensor INT8, zero point 0): each
    FULLY_CONNECTED reads an INT8 input and writes an INT8 output with fixed scales, and the
    K/V cache is INT8. Returns ({hf_module_name: (input_scale, output_scale)},
    {layer: (k_scale, v_scale)}), the latter read where attention consumes the cache, so the
    KV-shared layers 15-34 carry the scales of the layer whose cache they read."""
    m, g = dec.model, dec.model.subgraphs[0]
    opn = {v: k for k, v in S.BuiltinOperator.__dict__.items() if not k.startswith("_")}

    def sc(t):
        q = t.quantization
        return float(q.scale[0]) if q is not None and q.scale is not None and len(q.scale) == 1 else None

    lin, kv = {}, {}
    for op in g.operators:
        code = opn.get(m.operatorCodes[op.opcodeIndex].builtinCode)
        if code == "FULLY_CONNECTED":
            w, x, y = g.tensors[int(op.inputs[1])], g.tensors[int(op.inputs[0])], g.tensors[int(op.outputs[0])]
            n = _name(w)
            if sc(x) is None:
                continue
            L = re.search(r"/layer_(\d+)/", n)
            op_key = next((k for k in OPS if k in n), None)
            if L and op_key:
                name = HF.format(L=L.group(1)) + OPS[op_key].rsplit(".weight", 1)[0]
            elif "per_layer_model_projection" in n:
                name = PFX + "per_layer_model_projection"
            else:
                continue
            lin[name] = (sc(x), sc(y))
        elif code == "STABLEHLO_COMPOSITE":
            o = op.builtinOptions2 if getattr(op, "builtinOptions2", None) is not None else op.builtinOptions
            nm = getattr(o, "name", b"")
            nm = nm.decode() if isinstance(nm, bytes) else str(nm)
            if "runtime_bmm" not in nm:
                continue
            L = re.search(r"/layer_(\d+)/", _name(g.tensors[int(op.outputs[0])]))
            s = [sc(g.tensors[int(i)]) for i in op.inputs if i >= 0 and g.tensors[int(i)].type == S.TensorType.INT8]
            if L and s:
                kv.setdefault(int(L.group(1)), []).append(s[0])
    return lin, {L: tuple(v[:2]) for L, v in kv.items()}
