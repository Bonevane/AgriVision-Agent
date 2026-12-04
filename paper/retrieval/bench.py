"""Retrieval benchmark on the rag_v4 Q&A set (the ADRE retriever ablation,
on our corpus).

Retrievers, all over the same 202 rows the app indexes:
  bm25      Okapi BM25 (k1 1.5, b 0.75) on lowercased word tokens
  dense     all-MiniLM-L6-v2, the app's int8 ONNX: what the phone does today
  hybrid    min-max normalised alpha*dense + (1-alpha)*bm25, alpha 0.5 (ADRE)
  rrf       reciprocal rank fusion of dense and bm25 (k 60)
Each with and without the app's Pakistan filter (drop rows tagged NO), and
optionally with ADRE's +/-1 sibling expansion (the rows next to a hit in the
same file).

Metrics per question, averaged over questions with gold contexts:
  recall@k   share of the gold contexts in the top k
  hit@k      any gold or alternative context in the top k
  mrr        1 / rank of the first gold or alternative context (0 past k=20)
  ndcg@k     binary relevance, gold and alternatives both relevant
95% confidence intervals: bootstrap over questions (10,000 resamples).
Paired comparisons: two-sided sign-flip permutation test on per-question
differences (10,000 permutations) and bootstrap CI of the mean difference.

Usage (from the repo root):
    rag-agent/.venv/bin/python paper/retrieval/bench.py
Writes paper/retrieval/results/{RESULTS.md, results.json, per_question.csv}.
"""
import csv
import json
import math
import os
import re
import sys
from collections import Counter, defaultdict

import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from common.embed import MiniLM  # noqa: E402
from common.kb import ROOT, load_corpus, pakistan_ok  # noqa: E402

QA = os.path.join(ROOT, "rag-agent", "Dataset", "rag_v4", "eval", "qa_pairs.csv")
OUT = os.path.join(os.path.dirname(__file__), "results")
KS = [1, 3, 5, 8]
APP_K = 3
SEED = 20261205
STOP = set("a an the of to in for on at is are was were be been and or if it its this that with by from as "
           "what which how when who does do can i my me we our should would could will there their than then "
           "into about any some much many".split())


def tokens(s):
    return [t for t in re.findall(r"[a-z0-9]+(?:[.%][a-z0-9]+)?", s.lower()) if t not in STOP]


class BM25:
    def __init__(self, texts, k1=1.5, b=0.75):
        self.docs = [Counter(tokens(t)) for t in texts]
        self.len = np.array([sum(d.values()) for d in self.docs], float)
        self.avg = self.len.mean()
        df = Counter(w for d in self.docs for w in d)
        n = len(texts)
        self.idf = {w: math.log(1 + (n - c + 0.5) / (c + 0.5)) for w, c in df.items()}
        self.k1, self.b = k1, b

    def scores(self, q):
        s = np.zeros(len(self.docs))
        for w in set(tokens(q)):
            if w not in self.idf:
                continue
            for i, d in enumerate(self.docs):
                f = d.get(w, 0)
                if f:
                    s[i] += self.idf[w] * f * (self.k1 + 1) / (f + self.k1 * (1 - self.b + self.b * self.len[i] / self.avg))
        return s


def minmax(x, mask):
    v = x[mask]
    lo, hi = v.min(), v.max()
    return (x - lo) / (hi - lo) if hi > lo else np.zeros_like(x)


def ids(s):
    return [i.strip() for i in (s or "").split(";") if i.strip()]


def metrics(ranked, gold, alt):
    rel = set(gold) | set(alt)
    out = {}
    for k in KS:
        top = ranked[:k]
        out[f"recall@{k}"] = len(set(top) & set(gold)) / len(gold)
        out[f"hit@{k}"] = float(bool(set(top) & rel))
        dcg = sum(1 / math.log2(r + 2) for r, d in enumerate(top) if d in rel)
        idcg = sum(1 / math.log2(r + 2) for r in range(min(k, len(rel))))
        out[f"ndcg@{k}"] = dcg / idcg
    first = next((r for r, d in enumerate(ranked[:20]) if d in rel), None)
    out["mrr"] = 0.0 if first is None else 1 / (first + 1)
    return out


def boot_ci(x, rng, n=10000):
    x = np.asarray(x, float)
    means = x[rng.integers(0, len(x), (n, len(x)))].mean(1)
    return float(np.percentile(means, 2.5)), float(np.percentile(means, 97.5))


def perm_test(d, rng, n=10000):
    d = np.asarray(d, float)
    obs = abs(d.mean())
    if obs == 0:
        return 1.0
    signs = rng.choice([-1.0, 1.0], (n, len(d)))
    return float(((np.abs((signs * d).mean(1)) >= obs).sum() + 1) / (n + 1))


def siblings(docs):
    """+/-1 neighbours in the same file, the corpus's analogue of ADRE's
    sibling sections."""
    by_cat = defaultdict(list)
    for i, d in enumerate(docs):
        by_cat[d.category].append(i)
    nb = {}
    for idx in by_cat.values():
        for j, i in enumerate(idx):
            nb[i] = [idx[j - 1]] if j else []
            nb[i] += [idx[j + 1]] if j + 1 < len(idx) else []
    return nb


def main():
    os.makedirs(OUT, exist_ok=True)
    rng = np.random.default_rng(SEED)
    docs = load_corpus()
    doc_ids = [d.id for d in docs]
    pk_mask = np.array([pakistan_ok(d) for d in docs])
    qa = [r for r in csv.DictReader(open(QA, encoding="utf-8")) if ids(r["reference_context_ids"])]
    known = set(doc_ids)
    for r in qa:
        missing = [i for i in ids(r["reference_context_ids"]) + ids(r["alt_context_ids"]) if i not in known]
        assert not missing, (r["qid"], missing)

    print(f"{len(docs)} rows ({pk_mask.sum()} pass the Pakistan filter), {len(qa)} questions with gold contexts")
    emb = MiniLM()
    D = emb.embed([d.text for d in docs])
    Q = emb.embed([r["question"] for r in qa])
    dense_all = Q @ D.T
    bm = BM25([d.text for d in docs])
    bm_all = np.stack([bm.scores(r["question"]) for r in qa])
    nb = siblings(docs)

    def rank(scores, mask):
        s = np.where(mask, scores, -np.inf)
        order = np.argsort(-s, kind="stable")
        return [i for i in order if mask[i]]

    def ranked_ids(method, qi, mask):
        d, b = dense_all[qi], bm_all[qi]
        if method == "dense":
            order = rank(d, mask)
        elif method == "bm25":
            order = rank(b, mask)
        elif method == "hybrid":
            order = rank(0.5 * minmax(d, mask) + 0.5 * minmax(b, mask), mask)
        elif method == "rrf":
            rd = {i: r for r, i in enumerate(rank(d, mask))}
            rb = {i: r for r, i in enumerate(rank(b, mask))}
            order = rank(np.array([1 / (60 + rd.get(i, 1e9)) + 1 / (60 + rb.get(i, 1e9)) for i in range(len(docs))]), mask)
        else:
            raise ValueError(method)
        return order

    configs = []
    for filt in ["all", "pakistan"]:
        for method in ["bm25", "dense", "hybrid", "rrf"]:
            configs.append((method, filt))

    per_q = defaultdict(dict)
    summary = {}
    for method, filt in configs:
        mask = pk_mask if filt == "pakistan" else np.ones(len(docs), bool)
        name = f"{method}/{filt}"
        rows = []
        for qi, r in enumerate(qa):
            order = ranked_ids(method, qi, mask)
            m = metrics([doc_ids[i] for i in order], ids(r["reference_context_ids"]), ids(r["alt_context_ids"]))
            rows.append(m)
            per_q[r["qid"]][name] = m
        summary[name] = {k: float(np.mean([m[k] for m in rows])) for k in rows[0]}
        summary[name]["recall@3_ci"] = boot_ci([m["recall@3"] for m in rows], rng)
        summary[name]["mrr_ci"] = boot_ci([m["mrr"] for m in rows], rng)

    # Sibling expansion at the app's k=3: how much recall do neighbours add,
    # and at what cost in passages?
    sib = {}
    for method in ["dense", "hybrid"]:
        rec, n_pass = [], []
        for qi, r in enumerate(qa):
            order = ranked_ids(method, qi, pk_mask)[:APP_K]
            got = list(order)
            for i in order:
                got += [j for j in nb[i] if pk_mask[j] and j not in got]
            gold = ids(r["reference_context_ids"])
            rec.append(len({doc_ids[i] for i in got} & set(gold)) / len(gold))
            n_pass.append(len(got))
        sib[method] = {"recall": float(np.mean(rec)), "passages": float(np.mean(n_pass)),
                       "recall_ci": boot_ci(rec, rng)}

    # By category, the app's setting (dense, Pakistan filter, k=3) vs hybrid.
    by_cat = defaultdict(lambda: defaultdict(list))
    for r in qa:
        for name in ["dense/pakistan", "hybrid/pakistan", "bm25/pakistan"]:
            by_cat[r["category"]][name].append(per_q[r["qid"]][name]["recall@3"])

    # Gold rows the Pakistan filter makes unreachable.
    tag = {d.id: d.transfer for d in docs}
    blocked = [r["qid"] for r in qa if all(tag[i] == "NO" for i in ids(r["reference_context_ids"]))]
    partly = [r["qid"] for r in qa if any(tag[i] == "NO" for i in ids(r["reference_context_ids"]))]

    # Paired tests against the app's retriever.
    base = "dense/pakistan"
    tests = {}
    for other in ["bm25/pakistan", "hybrid/pakistan", "rrf/pakistan", "dense/all"]:
        out = {}
        for k in ["recall@3", "mrr"]:
            d = [per_q[r["qid"]][other][k] - per_q[r["qid"]][base][k] for r in qa]
            out[k] = {"mean_diff": float(np.mean(d)), "ci": boot_ci(d, rng), "p": perm_test(d, rng),
                      "better": int(sum(x > 0 for x in d)), "worse": int(sum(x < 0 for x in d))}
        tests[other] = out

    json.dump({"n_questions": len(qa), "n_rows": len(docs), "n_rows_pakistan": int(pk_mask.sum()),
               "summary": summary, "siblings_k3_pakistan": sib, "paired_vs_" + base: tests,
               "blocked_by_filter": blocked, "partly_blocked_by_filter": partly,
               "by_category_recall@3": {c: {n: float(np.mean(v)) for n, v in d.items()} for c, d in by_cat.items()}},
              open(os.path.join(OUT, "results.json"), "w"), indent=1)
    with open(os.path.join(OUT, "per_question.csv"), "w", newline="") as f:
        w = csv.writer(f)
        names = [f"{m}/{flt}" for m, flt in configs]
        w.writerow(["qid", "category"] + [f"{n} r@3" for n in names] + [f"{n} mrr" for n in names])
        for r in qa:
            w.writerow([r["qid"], r["category"]] + [f"{per_q[r['qid']][n]['recall@3']:.3f}" for n in names]
                       + [f"{per_q[r['qid']][n]['mrr']:.3f}" for n in names])

    md = ["# Retrieval benchmark", "",
          f"{len(qa)} Q&A pairs with gold contexts, over the {len(docs)} rows the app indexes "
          f"({pk_mask.sum()} pass the Pakistan filter). Generated by `paper/retrieval/bench.py`; "
          "the dense retriever is the app's own MiniLM ONNX, so `dense/pakistan` at k=3 is what the phone does.", "",
          "Recall@k: share of a question's gold rows in the top k. Hit@k: any gold or alternative row in the top k. "
          "95% bootstrap intervals in brackets.", "",
          "| Retriever / filter | R@1 | R@3 | R@5 | R@8 | Hit@3 | MRR | nDCG@5 |", "|---|---|---|---|---|---|---|---|"]
    for name, s in summary.items():
        lo, hi = s["recall@3_ci"]
        md.append(f"| {name} | {s['recall@1']:.3f} | **{s['recall@3']:.3f}** [{lo:.2f}, {hi:.2f}] | {s['recall@5']:.3f} | "
                  f"{s['recall@8']:.3f} | {s['hit@3']:.3f} | {s['mrr']:.3f} | {s['ndcg@5']:.3f} |")
    md += ["", f"## Against the app's retriever ({base})", "",
           "Mean per-question difference, 95% bootstrap CI, sign-flip permutation p, and how many questions got better / worse.", "",
           "| Retriever | ΔR@3 | p | better / worse | ΔMRR | p |", "|---|---|---|---|---|---|"]
    for other, t in tests.items():
        a, b = t["recall@3"], t["mrr"]
        md.append(f"| {other} | {a['mean_diff']:+.3f} [{a['ci'][0]:+.3f}, {a['ci'][1]:+.3f}] | {a['p']:.4f} | "
                  f"{a['better']} / {a['worse']} | {b['mean_diff']:+.3f} | {b['p']:.4f} |")
    md += ["", "## Sibling expansion (ADRE's +/-1 sections) at k=3, Pakistan filter", "",
           "| Retriever | Recall of gold rows | Passages given to the model |", "|---|---|---|"]
    for m, s in sib.items():
        md.append(f"| {m} + siblings | {s['recall']:.3f} [{s['recall_ci'][0]:.2f}, {s['recall_ci'][1]:.2f}] | {s['passages']:.1f} |")
    md += ["", "## Recall@3 by question category (Pakistan filter)", "",
           "| Category | n | BM25 | Dense (app) | Hybrid |", "|---|---|---|---|---|"]
    for c, d in sorted(by_cat.items()):
        md.append(f"| {c} | {len(d['dense/pakistan'])} | {np.mean(d['bm25/pakistan']):.3f} | "
                  f"{np.mean(d['dense/pakistan']):.3f} | {np.mean(d['hybrid/pakistan']):.3f} |")
    md += ["", "## The Pakistan filter", "",
           f"{len(blocked)} questions have only NO-tagged gold rows, so the filter makes them unanswerable by design "
           f"({', '.join(blocked) or 'none'}); {len(partly)} have at least one NO-tagged gold row. These are mostly "
           "questions about other countries' varieties and rates: the filter is doing its job, and the region-sensitive "
           "category should be scored on whether the answer declines or caveats, not on recall.", ""]
    open(os.path.join(OUT, "RESULTS.md"), "w").write("\n".join(md))
    print("\n".join(md))


if __name__ == "__main__":
    main()
