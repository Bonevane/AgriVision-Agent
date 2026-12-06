"""How much of Gemma 4's 262K vocabulary does AgriVision need?

Keep set = tokens seen at least `min_count` times in the training texts,
plus all special and byte-fallback tokens, closed under BPE merges (a kept
token's merge parents are kept, so the trimmed tokenizer can still build it).
A trimmed tokenizer.json is built for each keep set and run on held-out text:
coverage = held-out tokens unchanged; inflation = trimmed / full token count.
"""
import copy, glob, json, os, random, re, sys, csv
from collections import Counter
from tokenizers import Tokenizer

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = sys.argv[1]
full_json = json.load(open(os.path.join(HERE, "tokenizer.json")))
full = Tokenizer.from_str(json.dumps(full_json))
vocab = full_json["model"]["vocab"]
inv = {i: t for t, i in vocab.items()}
merges = [m.split(" ") if isinstance(m, str) else m for m in full_json["model"]["merges"]]
parents = {}
for a, b in merges:
    parents.setdefault(a + b, (a, b))

# ---------------------------------------------------------------- corpora
def domain_texts():
    out = {"domain_en": [], "domain_ur": []}
    for f in glob.glob(f"{REPO}/mobile-app/assets/rag/v4/*.csv"):
        for r in csv.DictReader(open(f, encoding="utf-8")):
            out["domain_en"].append(" ".join(v for v in r.values() if v))
    for r in csv.DictReader(open(f"{REPO}/rag-agent/Dataset/rag_v4/eval/qa_pairs.csv", encoding="utf-8")):
        out["domain_en"].append(r["question"] + " " + r["ground_truth"])
    rules = json.load(open(f"{REPO}/mobile-app/assets/rules/rust_rules.json"))
    def walk(x, key=""):
        if isinstance(x, dict):
            for k, v in x.items(): walk(v, k)
        elif isinstance(x, list):
            for v in x: walk(v, key)
        elif isinstance(x, str) and len(x) > 3:
            (out["domain_ur"] if key.endswith("ur") or re.search("[؀-ۿ]", x) else out["domain_en"]).append(x)
    walk(rules)
    for lang in ("en", "ur"):
        arb = json.load(open(f"{REPO}/mobile-app/lib/l10n/app_{lang}.arb"))
        out[f"domain_{lang}"] += [v for k, v in arb.items() if not k.startswith("@") and isinstance(v, str)]
    for line in open(f"{REPO}/paper/cases/cases.jsonl", encoding="utf-8"):
        c = json.loads(line)
        out["domain_en"].append(json.dumps(c["findings"]))  # tool-result style JSON
        out["domain_ur"].append(c["question_ur"])
    for f in glob.glob(f"{REPO}/mobile-app/lib/advisor/*.dart"):
        out["domain_en"].append(open(f).read())  # prompts, tool specs
    return out

texts = domain_texts()
# General text: ~/models/gemma4/corpus (see its README; random Wikipedia, cannot be re-fetched).
CORPUS = os.environ.get("GEMMA_CORPUS", os.path.expanduser("~/models/gemma4/corpus"))
texts["wiki_en"] = json.load(open(os.path.join(CORPUS, "wiki_en.json")))
texts["wiki_ur"] = json.load(open(os.path.join(CORPUS, "wiki_ur.json")))
texts["roman_ur"] = json.load(open(os.path.join(CORPUS, "roman_ur.json")))
rng = random.Random(0)
train, held = {}, {}
for k, v in texts.items():
    v = list(v); rng.shuffle(v); cut = int(len(v) * 0.8)
    train[k], held[k] = v[:cut], v[cut:]

counts = Counter()
for k, docs in train.items():
    for enc in full.encode_batch(docs, add_special_tokens=False):
        counts.update(enc.ids)

special = {a["id"] for a in full_json["added_tokens"]}
special |= {i for t, i in vocab.items() if re.fullmatch(r"<0x[0-9A-F]{2}>", t)}
special |= {i for t, i in vocab.items() if t.startswith("<") and t.endswith(">") and i < 300}  # control tokens at the start
special |= set(range(255999, 262144))  # multimodal / reserved tail kept as is

def closure(ids):
    keep = set(ids); stack = [inv[i] for i in ids if i in inv]
    while stack:
        t = stack.pop()
        p = parents.get(t)
        if p:
            for q in p:
                if q in vocab and vocab[q] not in keep:
                    keep.add(vocab[q]); stack.append(q)
    return keep

def trimmed_tokenizer(keep):
    j = copy.deepcopy(full_json)
    kept_tokens = {inv[i] for i in keep}
    j["model"]["vocab"] = {t: i for t, i in vocab.items() if i in keep}  # ids unchanged here; remap is a separate step
    j["model"]["merges"] = [m for m in full_json["model"]["merges"]
                            if all(x in kept_tokens for x in (m.split(" ") if isinstance(m, str) else m))
                            and "".join(m.split(" ") if isinstance(m, str) else m) in kept_tokens]
    return Tokenizer.from_str(json.dumps(j))

base = {k: [e.ids for e in full.encode_batch(v, add_special_tokens=False)] for k, v in held.items()}
rows = []
for mc in [1, 2, 3, 5, 10]:
    seen = {i for i, c in counts.items() if c >= mc}
    keep = closure(seen | special)
    tok = trimmed_tokenizer(keep)
    r = {"min_count": mc, "kept": len(keep), "share": len(keep) / len(vocab)}
    for k, docs in held.items():
        ids_full = base[k]
        ids_trim = [e.ids for e in tok.encode_batch(docs, add_special_tokens=False)]
        n_full = sum(map(len, ids_full)); n_trim = sum(map(len, ids_trim))
        cov = sum(i in keep for s in ids_full for i in s) / n_full
        unk = sum(i == vocab.get("<unk>") for s in ids_trim for i in s)
        r[k] = {"coverage": round(cov, 4), "inflation": round(n_trim / n_full, 4), "unk": unk}
    rows.append(r)
    print(json.dumps(r))

# Size: per-layer embedder 1284.5 MB + embedder 103.8 MB scale with vocab; output layer ~ 262144x1536 int4 ~ 201 MB inside decoder.
for r in rows:
    f = r["share"]
    r["est_file_mb_text_only"] = round(4.7 + (1284.5 + 103.8) * f + (818.3 - 201) + 201 * f + 44.3, 0)
json.dump({"rows": rows, "train_tokens": sum(counts.values()), "distinct_seen": len(counts),
           "corpora": {k: [len(train[k]), len(held[k]), sum(map(len, texts[k]))] for k in texts}},
          open(os.path.join(HERE, "vocab_study.json"), "w"), indent=1)
for r in rows:
    print(r["min_count"], r["kept"], f"{r['share']:.3f}", r["est_file_mb_text_only"], "MB")

print("--- id-rank prior + seen in domain/Urdu/Roman Urdu (count>=2)")
dom = Counter()
for k in ("domain_en", "domain_ur", "wiki_ur", "roman_ur"):
    for enc in full.encode_batch(train[k], add_special_tokens=False):
        dom.update(enc.ids)
rows2 = []
for N in [8000, 16000, 24000, 32000, 48000]:
    keep = closure({i for i in range(N)} | {i for i, c in dom.items() if c >= 2} | special)
    tok = trimmed_tokenizer(keep)
    r = {"top_ids": N, "kept": len(keep), "share": round(len(keep) / len(vocab), 4)}
    for k, docs in held.items():
        n_full = sum(map(len, base[k])); n_trim = sum(len(e.ids) for e in tok.encode_batch(docs, add_special_tokens=False))
        r[k] = round(n_trim / n_full, 4)
    f = len(keep) / len(vocab)
    r["est_mb"] = round(4.7 + (1284.5 + 103.8) * f + (818.3 - 201) + 201 * f + 44.3)
    rows2.append(r); print(json.dumps(r))
d = json.load(open(os.path.join(HERE, "vocab_study.json"))); d["rank_prior"] = rows2
json.dump(d, open(os.path.join(HERE, "vocab_study.json"), "w"), indent=1)
