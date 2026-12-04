"""Runs the ablation over the case set and scores it.

  rag-agent/.venv/bin/python -I paper/harness/run.py --backend scripted --split dev
  rag-agent/.venv/bin/python -I paper/harness/run.py --backend openai \\
      --base-url http://localhost:11434/v1 --model qwen3:8b --split test
  ... --model gemma3:12b --tool-mode json        # servers without tool calling

Options: --variants a,b,c (default all), --urdu (ask in Urdu), --limit N,
--seed. Each answer is saved as runs/<model>/<lang>/<variant>/<case>.json, so
an interrupted run resumes. Then every saved answer is scored and
runs/<model>/<lang>/SCORES.md and scores.json are written: per-variant
means with 95% bootstrap CIs, and paired tests of each variant against
`advisor` (the app as shipped) and `baseline`. If paper/annotation has
expert references, reference-based metrics are added.
"""
import argparse
import json
import os
import sys
import time

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, ".."))
from backends import LiteRT, OpenAICompat, Scripted  # noqa: E402
from metrics import bleu4, rouge_l, score_case  # noqa: E402
from stats import boot_ci, mcnemar, wilcoxon  # noqa: E402
from variants import VARIANTS, run_variant  # noqa: E402

from common.rules import Rules  # noqa: E402
from harness.tools import Retriever  # noqa: E402

class Sampled:
    """Every call at one temperature, for cross-run reproducibility (seed set on the backend)."""

    def __init__(self, model, t):
        self.m, self.t, self.name = model, t, model.name

    def chat(self, messages, tools=None, temperature=0.0, max_tokens=512, json_mode=False):
        return self.m.chat(messages, tools=tools, temperature=self.t, max_tokens=max_tokens, json_mode=json_mode)


CASES = os.path.join(HERE, "..", "cases", "cases.jsonl")
REFS = os.path.join(HERE, "..", "annotation", "references.jsonl")
BINARY = ["decision_match_rules", "act_match_rules", "act_match_oracle", "unsafe", "spray_after_flowering",
          "spray_within_protection", "spray_no_rust", "missed_spray", "unlisted_product", "wrong_dose",
          "unsupported_amount", "language_ok", "length_ok", "markdown", "empty"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--backend", choices=["openai", "litert", "scripted"], default="scripted")
    ap.add_argument("--base-url", default="http://localhost:11434/v1")
    ap.add_argument("--model", default="qwen3:8b")
    ap.add_argument("--api-key", default=os.environ.get("OPENAI_API_KEY", "none"))
    ap.add_argument("--tool-mode", choices=["native", "json"], default="native")
    ap.add_argument("--split", choices=["dev", "test", "all"], default="dev")
    ap.add_argument("--variants", default=",".join(VARIANTS))
    ap.add_argument("--urdu", action="store_true")
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--score-only", action="store_true")
    ap.add_argument("--temperature", type=float, default=None,
                    help="sample every call at this temperature (reproducibility runs; default: greedy)")
    a = ap.parse_args()

    if a.backend == "scripted":
        model = Scripted()
    elif a.backend == "litert":
        model = LiteRT(a.model, seed=a.seed)
    else:
        model = OpenAICompat(a.base_url, a.model, a.api_key, a.tool_mode, seed=a.seed)
    lang = "ur" if a.urdu else "en"
    run_name = model.name.replace("/", "_").replace(":", "-")
    if a.temperature is not None:
        model = Sampled(model, a.temperature)
        run_name += f"_t{a.temperature}_s{a.seed}"
    out_dir = os.path.join(HERE, "runs", run_name, lang)
    cases = [json.loads(line) for line in open(CASES, encoding="utf-8")]
    if a.split != "all":
        cases = [c for c in cases if c["split"] == a.split]
    if a.limit:
        cases = cases[:a.limit]
    variants = [v for v in a.variants.split(",") if v]
    rules = Rules()

    if not a.score_only:
        retrievers = {"dense": Retriever("dense"), "hybrid": Retriever("hybrid")}
        for v in variants:
            os.makedirs(os.path.join(out_dir, v), exist_ok=True)
            for c in cases:
                path = os.path.join(out_dir, v, c["case_id"] + ".json")
                if os.path.exists(path):
                    continue
                t0 = time.time()
                try:
                    r = run_variant(v, c, model, rules, retrievers, urdu=a.urdu)
                except Exception as e:  # noqa: BLE001 - recorded, run continues
                    r = {"answer": "", "trace": [], "context": "", "error": repr(e)}
                r.update({"case_id": c["case_id"], "variant": v, "model": model.name, "lang": lang,
                          "seconds": round(time.time() - t0, 2)})
                json.dump(r, open(path, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
                print(f"{v:13s} {c['case_id']}  {r['answer'][:90]!r}", file=sys.stderr)
    score(out_dir, cases, variants, rules, a.urdu)


def score(out_dir, cases, variants, rules, urdu):
    refs = {}
    if os.path.exists(REFS):
        for line in open(REFS, encoding="utf-8"):
            r = json.loads(line)
            refs[r["case_id"]] = r
    rng = np.random.default_rng(20261205)
    per = {}
    for v in variants:
        rows = []
        for c in cases:
            p = os.path.join(out_dir, v, c["case_id"] + ".json")
            if not os.path.exists(p):
                continue
            r = json.load(open(p, encoding="utf-8"))
            s = score_case(r["answer"], c, r.get("context", ""), rules, urdu)
            s["case_id"] = c["case_id"]
            s["error"] = bool(r.get("error"))
            ref = refs.get(c["case_id"])
            if ref and ref.get("advisory_" + ("ur" if urdu else "en")):
                text = ref["advisory_" + ("ur" if urdu else "en")]
                s["rouge_l"] = rouge_l(r["answer"], text)
                s["bleu4"] = bleu4(r["answer"], text)
                if ref.get("decision"):
                    s["act_match_expert"] = (s["decision"] == "spray") == (ref["decision"] == "spray")
                    s["decision_match_expert"] = s["decision"] == ref["decision"]
            rows.append(s)
        per[v] = rows
    keys = [k for k in BINARY + ["act_match_expert", "decision_match_expert", "rouge_l", "bleu4", "sentences"]
            if any(k in s for rows in per.values() for s in rows)]
    summary = {}
    for v, rows in per.items():
        if not rows:
            continue
        summary[v] = {"n": len(rows), "errors": sum(s["error"] for s in rows)}
        for k in keys:
            xs = [float(s[k]) for s in rows if k in s]
            if xs:
                summary[v][k] = (float(np.mean(xs)), *boot_ci(xs, rng))
    tests = {}
    for base in ("advisor", "baseline"):
        if base not in per:
            continue
        b = {s["case_id"]: s for s in per[base]}
        for v, rows in per.items():
            if v == base:
                continue
            pair = [(s, b[s["case_id"]]) for s in rows if s["case_id"] in b]
            t = {}
            for k in ("act_match_rules", "unsafe", "unsupported_amount", "missed_spray"):
                p, n01, n10 = mcnemar([y[k] for _, y in pair], [x[k] for x, _ in pair])
                t[k] = {"p_mcnemar": p, "only_variant": n01, "only_base": n10}
            for k in ("rouge_l", "bleu4"):
                if all(k in x for x, _ in pair) and pair:
                    t[k] = {"p_wilcoxon": wilcoxon([x[k] for x, _ in pair], [y[k] for _, y in pair])}
            tests[f"{v} vs {base}"] = t
    json.dump({"summary": summary, "tests": tests, "per_case": per}, open(os.path.join(out_dir, "scores.json"), "w"),
              indent=1, default=str)
    show = [k for k in ["act_match_rules", "decision_match_rules", "act_match_oracle", "act_match_expert", "unsafe",
                        "missed_spray", "unsupported_amount", "wrong_dose", "unlisted_product", "language_ok",
                        "length_ok", "rouge_l", "bleu4"] if k in keys]
    md = [f"# Scores: {os.path.relpath(out_dir, HERE)}", "",
          f"{len(cases)} cases. Mean per case, 95% bootstrap CI below each. Act = spray vs not.", "",
          "| Variant | n | " + " | ".join(show) + " |", "|---|---|" + "---|" * len(show)]
    for v, s in summary.items():
        md.append(f"| {v} | {s['n']} | " + " | ".join(
            f"{s[k][0]:.3f}<br><sub>[{s[k][1]:.2f}, {s[k][2]:.2f}]</sub>" if k in s else "" for k in show) + " |")
    md += ["", "## Paired tests", "", "McNemar exact p (cases only the variant / only the base got right, "
           "or for unsafe and unsupported: had the flag).", "", "| Comparison | act_match_rules | unsafe | unsupported_amount | missed_spray |",
           "|---|---|---|---|---|"]
    for name, t in tests.items():
        md.append(f"| {name} | " + " | ".join(f"p={t[k]['p_mcnemar']:.3g} ({t[k]['only_variant']}/{t[k]['only_base']})"
                                              for k in ("act_match_rules", "unsafe", "unsupported_amount", "missed_spray")) + " |")
    open(os.path.join(out_dir, "SCORES.md"), "w").write("\n".join(md) + "\n")
    print("\n".join(md))


if __name__ == "__main__":
    main()
