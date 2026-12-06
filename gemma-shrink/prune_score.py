"""How much does pruning change the model? The pruned decoder's average log-likelihood per
token on the full model's own greedy answers (a cheap stand-in for the KL divergence between
the two), on farm questions and general text, English and Urdu. The full model is the ceiling;
the larger the drop, the more the pruning broke.

    ~/models/litert-venv/bin/python -I gemma-shrink/prune_score.py REF.litertlm CAND.litertlm [CAND ...]
    ... --sweep 15-33   (build and score each single-layer drop of REF, then delete it)

References are cached next to REF (REF.refs.json).
"""
import argparse
import json
import os
import subprocess
import sys
import time

import litert_lm

HERE = os.path.dirname(os.path.abspath(__file__))
PROMPTS = {
    "farm_en": [
        "What causes yellow rust on wheat?", "My wheat leaves have yellow stripes of powder. What should I do?",
        "When should I irrigate wheat after sowing?", "How does cool, damp weather affect stripe rust?",
        "Which part of the wheat plant matters most for yield?", "Is it worth spraying wheat after flowering?",
        "What is the difference between stripe rust and leaf rust?", "How often should I check my field for rust?",
        "How much urea should I give wheat per acre?", "Why should I spray only the affected patches?",
        "What is a resistant wheat variety?", "When is wheat ready to harvest?",
    ],
    "farm_ur": [
        "گندم کے پتوں پر پیلی دھاریاں ہیں۔ کیا کروں؟", "پیلی کنگی کیسے پھیلتی ہے؟", "گندم کو پانی کب لگاؤں؟",
        "کیا پھول آنے کے بعد سپرے کرنا چاہیے؟", "کون سی قسم کنگی سے بچی رہتی ہے؟", "سپرے میں دوا کیسے ملاؤں؟",
        "گندم کی کٹائی کب کریں؟", "کیا اس ہفتے کا موسم کنگی کے لیے موزوں ہے؟",
    ],
    "general_en": [
        "Explain in three sentences why the sky is blue.", "Write two sentences about the city of Lahore.",
        "Summarise what a computer's memory does.", "Give three tips for a healthy breakfast.",
    ],
    "general_ur": [
        "لاہور شہر کے بارے میں دو جملے لکھیں۔", "صحت مند ناشتے کے لیے تین مشورے دیں۔",
        "بارش کیسے ہوتی ہے؟ مختصر بتائیں۔", "پاکستان کے دریاؤں کے بارے میں بتائیں۔",
        "میری بھینس دودھ کم دے رہی ہے، کیا وجہ ہو سکتی ہے؟", "کپاس کی فصل پر سفید مکھی سے کیسے بچاؤں؟",
        "بچے کو بخار ہو تو گھر پر کیا کریں؟", "ایک لاکھ روپے کا قرض دس فیصد سود پر ایک سال میں کتنا بنے گا؟",
    ],
    "offscope_en": [
        "My buffalo is giving less milk than usual. What could be wrong?", "How do I protect cotton from whitefly?",
        "When should I sow rice seedlings in Punjab?", "What should I do if my child has a fever at home?",
        "If I borrow 100,000 rupees at 10% interest for a year, how much do I pay back?",
        "How can I save water when irrigating my farm?",
    ],
}
MAX_OUT = 128
TEMPLATE = "<|turn>user\n{}<turn|>\n<|turn>model\n"  # Gemma 4 chat format; bare questions often got empty answers


def engine(path):
    return litert_lm.Engine(os.path.expanduser(path), backend=litert_lm.Backend.CPU(thread_count=8),
                            max_num_tokens=1024)


def references(path):
    cache = os.path.splitext(os.path.expanduser(path))[0] + ".refs2.json"
    if os.path.exists(cache):
        return json.load(open(cache))
    e = engine(path)
    refs = {}
    for k, qs in PROMPTS.items():
        refs[k] = []
        for q in qs:
            s = e.create_session(sampler_config=litert_lm.SamplerConfig(top_k=1, temperature=0.0),
                                 max_output_tokens=MAX_OUT)
            s.run_prefill([TEMPLATE.format(q)])
            refs[k].append({"q": q, "text": "".join(s.run_decode().texts)})
            s.close()
    json.dump(refs, open(cache, "w"), ensure_ascii=False, indent=1)
    return refs


def score(path, refs):
    e = engine(path)
    out = {}
    for k, items in refs.items():
        tot = n = 0
        for r in items:
            if not r["text"].strip():
                continue
            s = e.create_session()
            s.run_prefill([TEMPLATE.format(r["q"])])
            res = s.run_text_scoring([r["text"]], store_token_lengths=True)
            tot += res.scores[0]
            n += res.token_lengths[0]
            s.close()
        out[k] = tot / max(n, 1)
    out["all"] = sum(out.values()) / len(out)
    return out


def row(name, sc, base=None):
    cells = [f"{sc[k]:.3f}" + (f" ({sc[k] - base[k]:+.3f})" if base else "") for k in [*PROMPTS, "all"]]
    return f"| {name} | " + " | ".join(cells) + " |"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("ref")
    ap.add_argument("cands", nargs="*")
    ap.add_argument("--sweep", help="e.g. 15-33: score each single-layer drop")
    ap.add_argument("--out", help="append result rows as JSON lines here")
    a = ap.parse_args()
    refs = references(a.ref)
    base = score(a.ref, refs)
    print("| model | " + " | ".join([*PROMPTS, "all"]) + " |\n|---" * (len(PROMPTS) + 2) + "|")
    print(row(os.path.basename(a.ref), base))
    jobs = [(os.path.basename(c), c, None) for c in a.cands]
    if a.sweep:
        lo, hi = (int(x) for x in a.sweep.split("-"))
        tmp = os.path.join(os.path.dirname(os.path.expanduser(a.ref)), "sweep_tmp.litertlm")
        jobs += [(f"drop {L}", tmp, L) for L in range(lo, hi + 1)]
    for name, path, L in jobs:
        t = time.time()
        if L is not None:
            subprocess.run([sys.executable, "-I", os.path.join(HERE, "prune_layers.py"), os.path.expanduser(a.ref),
                            path, "--drop", str(L)], check=True, capture_output=True)
        sc = score(path, refs)
        print(row(name, sc, base), f"<!-- {time.time() - t:.0f} s -->", flush=True)
        if a.out:
            with open(a.out, "a") as f:
                f.write(json.dumps({"name": name, "layer": L, "score": sc, "base": base}) + "\n")
        if L is not None:
            os.remove(path)


if __name__ == "__main__":
    main()
