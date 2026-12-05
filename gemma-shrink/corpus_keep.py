"""Tier 2 keep set (The Vocabulary Tax's corpus rule): the tokens the app's text actually uses.

Keeps
  * the control block at the front, every byte-fallback token, and the non-placeholder
    user-defined tokens (turn, tool-call, image markers, whitespace runs);
  * every single-character piece of a Latin or Arabic-script letter, digit, punctuation or
    symbol, so a word the corpus never had is spelled letter by letter, not in raw bytes;
  * every token seen at least --min-count times when the phone's SentencePiece model encodes
    all of the app's text and 80% of each general corpus (the other 20% is held out to
    measure the cost);
  * optionally (--top-score N) the N Latin/Arabic-script pieces with the highest score;
  * with --all-urdu, every Arabic-script piece (8,457): dropping Urdu pieces made Gemma write
    broken Urdu when it reached for one;
  * closed under BPE merges: a kept token's merge parents are kept, so the trimmed
    tokenizer can still build it.

Corpora: the app's own text (knowledge base, Q&A, rules, app strings, Advisor prompts and
tools, case findings and questions, advice cards, harness prompts) and general English, Urdu
and Roman Urdu (JSON lists of strings in --general).

    ~/models/litert-venv/bin/python -I gemma-shrink/corpus_keep.py SP.spiece tokenizer.json \\
        --general DIR --out keep_corpus.npy [--min-count 1]

Then: trim_vocab.py SRC DST --keep-ids keep_corpus.npy
"""
import argparse
import csv
import glob
import json
import os
import random
import re
from collections import Counter

import numpy as np
import sentencepiece as spm
from sentencepiece import sentencepiece_model_pb2 as spb

from trim_vocab import ok_char

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def app_texts():
    en, ur = [], []
    for f in glob.glob(f"{REPO}/mobile-app/assets/rag/v4/*.csv"):
        for r in csv.DictReader(open(f, encoding="utf-8")):
            en.append(" ".join(v for v in r.values() if v))
        for row in csv.reader(open(f, encoding="utf-8")):  # each cell and header on its own too
            en.extend(c for c in row if c)
    qa = f"{REPO}/rag-agent/Dataset/rag_v4/eval/qa_pairs.csv"
    if os.path.exists(qa):
        for r in csv.DictReader(open(qa, encoding="utf-8")):
            en.append(r["question"] + " " + r["ground_truth"])

    def walk(x, key=""):
        if isinstance(x, dict):
            for k, v in x.items():
                walk(v, k)
        elif isinstance(x, list):
            for v in x:
                walk(v, key)
        elif isinstance(x, str) and len(x) > 1:
            (ur if re.search("[؀-ۿ]", x) else en).append(x)

    walk(json.load(open(f"{REPO}/mobile-app/assets/rules/rust_rules.json", encoding="utf-8")))
    walk(json.load(open(f"{REPO}/mobile-app/assets/triage/advice.json", encoding="utf-8")))
    walk(json.load(open(f"{REPO}/mobile-app/assets/triage/labels.json", encoding="utf-8")))
    for lang in ("en", "ur"):
        arb = json.load(open(f"{REPO}/mobile-app/lib/l10n/app_{lang}.arb", encoding="utf-8"))
        (en if lang == "en" else ur).extend(v for k, v in arb.items() if not k.startswith("@") and isinstance(v, str))
    for line in open(f"{REPO}/paper/cases/cases.jsonl", encoding="utf-8"):
        c = json.loads(line)
        en += [json.dumps(c["findings"]), c["question_en"]]
        ur.append(c["question_ur"])
    for f in glob.glob(f"{REPO}/mobile-app/lib/advisor/*.dart") + glob.glob(f"{REPO}/paper/harness/*.py"):
        en.append(open(f, encoding="utf-8").read())
    return {"app_en": en, "app_ur": ur}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("spiece")
    ap.add_argument("hf_tokenizer")
    ap.add_argument("--general", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--min-count", type=int, default=1)
    ap.add_argument("--all-urdu", action="store_true")
    ap.add_argument("--hold-out-app", action="store_true",
                    help="hold out 20%% of the app's own text too (to measure; the shipped build covers all of it)")
    ap.add_argument("--top-score", type=int, default=0,
                    help="also keep the N Latin/Arabic-script pieces with the highest SentencePiece score "
                         "(roughly the most common in Gemma's own training text)")
    a = ap.parse_args()

    sp = spm.SentencePieceProcessor(model_file=a.spiece)
    proto = spb.ModelProto()
    proto.ParseFromString(open(a.spiece, "rb").read())
    pieces = proto.pieces
    hf = json.load(open(a.hf_tokenizer, encoding="utf-8"))
    vocab = hf["model"]["vocab"]
    parents = {}
    for m in hf["model"]["merges"]:
        x, y = m.split(" ") if isinstance(m, str) else m
        parents.setdefault(x + y, (x, y))

    texts = app_texts()
    for f in sorted(glob.glob(os.path.join(a.general, "*.json"))):
        d = json.load(open(f, encoding="utf-8"))
        texts[os.path.basename(f)[:-5]] = [x if isinstance(x, str) else x.get("text", "") for x in d]
    rng = random.Random(0)
    train, held = {}, {}
    for k, v in texts.items():
        v = [t for t in v if t]
        rng.shuffle(v)
        if k.startswith("app_") and not a.hold_out_app:
            train[k] = v  # the app's own text is always covered in full
            continue
        cut = int(len(v) * 0.8)
        train[k], held[k] = v[:cut], v[cut:]

    counts = Counter()
    for docs in train.values():
        for ids in sp.encode(docs):
            counts.update(ids)

    T = spb.ModelProto.SentencePiece
    first_normal = next(i for i, p in enumerate(pieces) if p.type == T.NORMAL)
    keep = set(range(first_normal))
    for i, p in enumerate(pieces):
        if p.type in (T.BYTE, T.CONTROL, T.UNKNOWN):
            keep.add(i)
        elif p.type == T.USER_DEFINED and not re.fullmatch(r"<unused\d+>", p.piece):
            keep.add(i)
        elif p.type == T.NORMAL and len(p.piece.replace("▁", "")) <= 1 and all(ok_char(c) for c in p.piece):
            keep.add(i)
    keep |= {i for i, c in counts.items() if c >= a.min_count}
    if a.all_urdu:
        keep |= {i for i, p in enumerate(pieces) if p.type == T.NORMAL and all(ok_char(c) for c in p.piece)
                 and re.search("[\u0600-\u06ff\u0750-\u077f\ufb50-\ufdff\ufe70-\ufeff]", p.piece)}
    if a.top_score:
        cand = [i for i, p in enumerate(pieces) if p.type == T.NORMAL and all(ok_char(c) for c in p.piece)]
        cand.sort(key=lambda i: -pieces[i].score)
        keep |= set(cand[:a.top_score])
    stack = [pieces[i].piece for i in keep]
    while stack:
        t = stack.pop()
        for q in parents.get(t, ()):
            j = vocab.get(q)
            if j is not None and j not in keep and pieces[j].piece == q:
                keep.add(j)
                stack.append(q)
    keep = np.array(sorted(keep), np.int64)
    np.save(a.out, keep)
    print(f"kept {len(keep)} of {len(pieces)} ({len(keep) / len(pieces):.1%}), min count {a.min_count}, "
          f"top by score {a.top_score}")

    # Cost on held-out text: how many more tokens with the trimmed vocabulary.
    kept = set(keep.tolist())
    trim = spb.ModelProto()
    trim.CopyFrom(proto)
    del trim.pieces[:]
    trim.pieces.extend(pieces[int(i)] for i in keep)
    sp_trim = spm.SentencePieceProcessor(model_proto=trim.SerializeToString())
    print("\n| held-out text | texts | tokens before | after | change |\n|---|---|---|---|---|")
    for k, docs in held.items():
        n0 = sum(len(x) for x in sp.encode(docs))
        n1 = sum(len(x) for x in sp_trim.encode(docs))
        print(f"| {k} | {len(docs)} | {n0} | {n1} | {100 * (n1 / max(n0, 1) - 1):+.1f}% |")
    assert all(i in kept for i in range(first_normal))


if __name__ == "__main__":
    main()
