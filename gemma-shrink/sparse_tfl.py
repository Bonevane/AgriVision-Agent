"""Rebuild a sparse copy of one .litertlm TFLite section from its first and last bytes, then list tensors and ops."""
import subprocess, sys, struct
import tflite
U = "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm"
beg, end, name, tail = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3], int(sys.argv[4]) if len(sys.argv) > 4 else 1 << 20
size = end - beg
def get(a, b):
    return subprocess.run(["curl", "-sL", "-r", f"{a}-{b}", U], capture_output=True, check=True).stdout
if len(sys.argv) < 6:
 with open(name, "wb") as f:
    f.truncate(size)
    f.seek(0); f.write(get(beg, beg + (1 << 16) - 1))
    f.seek(size - tail); f.write(get(end - tail, end - 1))
buf = open(name, "rb").read()
m = tflite.Model.GetRootAsModel(buf, 0)
print("subgraphs", m.SubgraphsLength(), "buffers", m.BuffersLength(), "desc", m.Description())
ops = {tflite.BuiltinOperator.__dict__[k]: k for k in dir(tflite.BuiltinOperator) if not k.startswith("_")}
types = {tflite.TensorType.__dict__[k]: k for k in dir(tflite.TensorType) if not k.startswith("_")}
for s in range(m.SubgraphsLength()):
    g = m.Subgraphs(s)
    print("== subgraph", s, g.Name(), "tensors", g.TensorsLength(), "ops", g.OperatorsLength())
    for i in range(g.OperatorsLength()):
        op = g.Operators(i); code = m.OperatorCodes(op.OpcodeIndex())
        print("  op", ops.get(max(code.BuiltinCode(), code.DeprecatedBuiltinCode())), [op.Inputs(j) for j in range(op.InputsLength())], "->", [op.Outputs(j) for j in range(op.OutputsLength())])
    for t in range(g.TensorsLength()):
        T = g.Tensors(t); b = m.Buffers(T.Buffer())
        q = T.Quantization()
        qs = f" q:{q.ScaleLength()} scales axis {q.QuantizedDimension()}" if q and q.ScaleLength() else ""
        print("  T", t, T.Name(), T.ShapeAsNumpy() if T.ShapeLength() else [], types.get(T.Type()), "buf", T.Buffer(), "off", b.Offset(), "size", b.Size(), qs)
