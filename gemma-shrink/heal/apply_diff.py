"""Write heal.py's changed integers (export_diff.py's .npz) into a .litertlm whose decoder has
Google's original weights, e.g. the vocabulary-trimmed text file. Then prune the dropped layers
with prune_layers.py.

    ~/models/litert-venv/bin/python -I gemma-shrink/heal/apply_diff.py \\
        ~/models/gemma4/gemma-4-E2B-it-trim-text.litertlm diff.npz ~/models/gemma4/healed.litertlm
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from google_weights import Decoder  # noqa: E402


def main():
    src, diff, dst = sys.argv[1:4]
    # --skip-mlp A-B: leave those layers' feed-forward weights to width_prune.py --diff
    skip = None
    if "--skip-mlp" in sys.argv:
        lo, hi = (int(v) for v in sys.argv[sys.argv.index("--skip-mlp") + 1].split("-"))
        skip = range(lo, hi + 1)
    d = np.load(diff)
    dec = Decoder(src, workdir=os.path.dirname(os.path.abspath(dst)))
    try:
        ws = dec.weights()
        new = {}
        for key in d.files:
            k, part = key.rsplit("|", 1)
            if part != "idx":
                continue
            if skip is not None and ".mlp." in k and int(k.split("layers.")[1].split(".")[0]) in skip:
                continue
            q = ws[k]["q"].copy().reshape(-1)
            q[d[k + "|idx"]] = d[k + "|val"]
            new[k] = q.reshape(ws[k]["q"].shape)
        dec.write(new, dst)
        print(f"{len(new)} weights updated -> {dst}")
    finally:
        dec.close()


if __name__ == "__main__":
    main()
