import subprocess, sys
U = "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm"
beg, name = int(sys.argv[1]), sys.argv[2]
regions = [tuple(map(int, r.split(":"))) for r in sys.argv[3:]]
with open(name, "r+b") as f:
    for a, n in regions:
        d = subprocess.run(["curl", "-sL", "-r", f"{beg+a}-{beg+a+n-1}", U], capture_output=True, check=True).stdout
        f.seek(a); f.write(d)
