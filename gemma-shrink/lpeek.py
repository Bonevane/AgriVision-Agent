"""Minimal .litertlm header reader (schema/core/litertlm_header_schema.fbs) from the first bytes of a file."""
import struct, sys
b = open(sys.argv[1], "rb").read()
end = struct.unpack_from("<Q", b, 0x18)[0]
fb = b[0x20:end]
u32 = lambda o: struct.unpack_from("<I", fb, o)[0]
def table(pos):
    vt = pos - struct.unpack_from("<i", fb, pos)[0]
    vlen = struct.unpack_from("<H", fb, vt)[0]
    def field(i):
        if 4 + 2 * i >= vlen: return None
        off = struct.unpack_from("<H", fb, vt + 4 + 2 * i)[0]
        return pos + off if off else None
    return field
def deref(p): return p + u32(p)
def vec(p):
    p = deref(p); n = u32(p); return [p + 4 + 4 * i for i in range(n)]
def string(p):
    p = deref(p); n = u32(p); return fb[p + 4:p + 4 + n].decode()
TYPES = ["NONE","GenericBinaryData","Deprecated","TFLiteModel","SP_Tokenizer","LlmMetadataProto","HF_Tokenizer_Zlib","TFLiteWeights","EmbeddingMetadataProto","ExecutorMetadataProto"]
def kv(p):
    f = table(deref(p)); key = string(f(0)); vt = fb[f(1)]; vp = deref(f(2)); vf = table(vp)
    if vt == 9: val = string(vf(0))
    elif vf(0) is None: val = 0
    else: val = fb[vf(0)]
    return key, val
root = table(u32(0))
secmeta = table(deref(root(1)))
total = 0
for so in vec(secmeta(0)):
    f = table(deref(so))
    items = dict(kv(p) for p in vec(f(0))) if f(0) else {}
    beg = struct.unpack_from("<Q", fb, f(1))[0]; en = struct.unpack_from("<Q", fb, f(2))[0]
    dt = fb[f(3)] if f(3) else 0
    total += en - beg
    print(f"{TYPES[dt] if dt < len(TYPES) else dt:22s} {(en-beg)/1e6:9.1f} MB  {beg} {en} {items}")
print(f"total {total/1e6:.1f} MB")
