"""Tier 0: repack a .litertlm without some of its sections (by default the audio encoder and
adapter), with Google's own builder, so nothing inside the kept models changes.

    ~/models/litert-venv/bin/python -I gemma-shrink/repack.py \\
        ~/models/gemma4/gemma-4-E2B-it.litertlm ~/models/gemma4/gemma-4-E2B-it-noaudio.litertlm

    --drop audio,vision   drops both (text-only build)
    --list                only prints the sections
    --dedupe              let the builder move weights into their own sections and share
                          duplicates (about 100 MB more off, outputs identical on the Mac with
                          litert-lm 0.20.1; the phone's flutter_gemma bundles native 0.13.1,
                          so check it loads there before shipping it)

Needs litert-lm-builder (pip). The unpacked sections go to a temp folder next to the output
and are removed afterwards.
"""
import argparse
import os
import re
import shutil
import tempfile

from litert_lm_builder import litertlm_builder


def blocks(toml_text):
    """(head, [section blocks]) of the builder's model.toml."""
    parts = re.split(r"(?m)^\[\[section\]\]\n", toml_text)
    return parts[0], parts[1:]


def describe(block):
    st = re.search(r'section_type = "([^"]+)"', block)
    mt = re.search(r'model_type = "([^"]+)"', block)
    dp = re.search(r'data_path = "([^"]+)"', block)
    return (st.group(1) if st else "?"), (mt.group(1) if mt else ""), (dp.group(1) if dp else "")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("src")
    ap.add_argument("dst", nargs="?")
    ap.add_argument("--drop", default="audio", help="comma list of words matched against model_type")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--dedupe", action="store_true")
    a = ap.parse_args()
    drop = [w.strip().lower() for w in a.drop.split(",") if w.strip()]

    work = tempfile.mkdtemp(prefix="litertlm_", dir=os.path.dirname(os.path.abspath(a.dst or a.src)))
    try:
        toml_path = litertlm_builder.unpack(a.src, work)
        head, secs = blocks(open(toml_path, encoding="utf-8").read())
        keep = []
        for b in secs:
            st, mt, dp = describe(b)
            size = os.path.getsize(os.path.join(work, dp)) / 1e6 if dp and os.path.exists(os.path.join(work, dp)) else 0
            gone = any(w in mt.lower() for w in drop)
            print(f"{'DROP' if gone else 'keep'}  {st:<14} {mt:<28} {size:9.1f} MB  {dp}")
            if not gone:
                keep.append(b)
        if a.list or not a.dst:
            return
        out_toml = os.path.join(work, "model_kept.toml")
        open(out_toml, "w", encoding="utf-8").write(head + "".join("[[section]]\n" + b for b in keep))
        if a.dedupe:
            litertlm_builder.pack(out_toml, os.path.expanduser(a.dst), weights_in_model_graph=False,
                                  dedupe_shared_weights=True)
        else:  # same layout as Google's file: weights stay inside each model
            litertlm_builder.pack(out_toml, os.path.expanduser(a.dst), weights_in_model_graph=True)
        print(f"\n{a.src}: {os.path.getsize(a.src) / 1e6:.1f} MB -> {a.dst}: {os.path.getsize(a.dst) / 1e6:.1f} MB")
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
