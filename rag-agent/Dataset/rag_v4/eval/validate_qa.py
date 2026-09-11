"""Enforces the RAGAS eval-set methodology (see METHODOLOGY.md).

Exits non-zero on any violation. No result should be reported from a set that
does not pass this. Run after ANY corpus rebuild.

Usage:  python3 eval/validate_qa.py [qa_file.csv] [--strict]
        --strict also fails on unsigned-off pairs (required before publishing
        numbers; omit while the set is still being drafted).
"""
import csv, glob, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
CORPUS = os.path.dirname(HERE)
SKIP = {"decisions.csv", "pending_verification.csv"}
STOP = set("a an the of to in for on at is are was were be been and or if it its this that with "
           "how what when which do does i my me you your from as by can should would will there "
           "their they them we us not no yes has have had".split())


def corpus_rows():
    rows = {}
    for f in glob.glob(os.path.join(CORPUS, "*.csv")):
        if os.path.basename(f) in SKIP:
            continue
        for r in csv.DictReader(open(f, encoding="utf-8")):
            if r.get("id"):
                rows[r["id"]] = r
    return rows


def quarantined():
    p = os.path.join(CORPUS, "pending_verification.csv")
    if not os.path.exists(p):
        return set()
    return {r["id"] for r in csv.DictReader(open(p, encoding="utf-8")) if r.get("id")}


def toks(s):
    return {w for w in re.findall(r"[a-z0-9.%/-]+", s.lower()) if w not in STOP and len(w) > 2}


def nums(s):
    return set(re.findall(r"\d+(?:\.\d+)?", s))


class Report:
    def __init__(self):
        self.errors, self.warnings = [], []

    def err(self, qid, check, msg):
        self.errors.append((qid, check, msg))

    def warn(self, qid, check, msg):
        self.warnings.append((qid, check, msg))


def validate(path, strict=False):
    rows, quar, rep = corpus_rows(), quarantined(), Report()
    pairs = list(csv.DictReader(open(path, encoding="utf-8")))
    seen_q = {}
    exercised = set()

    for p in pairs:
        qid = p["qid"]
        refs = [c.strip() for c in p.get("reference_context_ids", "").split(";") if c.strip()]
        ctx_text = ""

        # --- references resolve, and are not quarantined
        for c in refs:
            if c in quar:
                rep.err(qid, "exclusion", f"rests on quarantined row {c}")
            elif c not in rows:
                rep.err(qid, "reference", f"unknown context id {c}")
            else:
                exercised.add(c)
                ctx_text += " " + rows[c]["content"]

        cat = p.get("category", "")
        if cat != "out_of_scope" and not refs:
            rep.err(qid, "reference", "no reference context for an in-scope question")

        # --- M1 grounding: numbers asserted in the answer must appear in the contexts
        if refs and cat != "out_of_scope":
            missing = nums(p["ground_truth"]) - nums(ctx_text)
            missing = {m for m in missing if len(m) > 1}
            if missing:
                rep.err(qid, "grounding", f"numbers not in cited context: {sorted(missing)}")

        # --- M1 source_quote present
        if cat != "out_of_scope" and not p.get("source_quote", "").strip():
            rep.err(qid, "grounding", "source_quote is empty")

        # --- M3 lexical overlap: question must not be a near-copy of its context
        if refs:
            qt = toks(p["question"])
            if qt:
                ov = len(qt & toks(ctx_text)) / len(qt)
                if ov > 0.80:
                    rep.err(qid, "lexical", f"question/context overlap {ov:.0%} (>80%)")
                elif ov > 0.65:
                    rep.warn(qid, "lexical", f"question/context overlap {ov:.0%}")

        # --- M4 answer leak: question must not contain the answer's distinctive numbers
        gt_nums = {n for n in nums(p["ground_truth"]) if len(n) > 1}
        leaked = gt_nums & nums(p["question"])
        if leaked:
            rep.warn(qid, "leak", f"answer figures appear in the question: {sorted(leaked)}")

        # --- region consistency
        if "pakistan" in p.get("region", "").lower():
            for c in refs:
                if c in rows and rows[c].get("transfers_to_pakistan") == "NO":
                    rep.err(qid, "region", f"Pakistan question rests on NO-transfer row {c}")

        # --- low-confidence sourcing must be declared
        for c in refs:
            if c in rows and rows[c].get("confidence", "").strip().startswith("Medium"):
                if p.get("low_confidence_source", "").lower() not in ("yes", "y", "true"):
                    rep.err(qid, "confidence",
                            f"rests on Medium-confidence row {c} without low_confidence_source=yes")

        # --- counter_parametric must declare what it contradicts
        if cat == "counter_parametric" and not p.get("parametric_claim", "").strip():
            rep.err(qid, "category", "counter_parametric without parametric_claim")

        # --- out_of_scope must state expected behaviour
        if cat == "out_of_scope" and not p.get("expected_behaviour", "").strip():
            rep.err(qid, "category", "out_of_scope without expected_behaviour")

        # --- M2 sign-off
        if strict and not p.get("verified_by", "").strip():
            rep.err(qid, "signoff", "not signed off by a human reviewer")

        # --- duplicate questions
        key = " ".join(sorted(toks(p["question"])))
        if key in seen_q:
            rep.err(qid, "duplicate", f"near-duplicate of {seen_q[key]}")
        seen_q[key] = qid

    # ---------------- report ----------------
    import collections
    print(f"corpus rows: {len(rows)}    qa pairs: {len(pairs)}")
    print("categories:", dict(collections.Counter(p.get("category", "?") for p in pairs)))
    signed = sum(1 for p in pairs if p.get("verified_by", "").strip())
    print(f"human-signed-off: {signed}/{len(pairs)}"
          + ("" if strict else "   (not enforced; pass --strict before reporting results)"))
    cov = len(exercised) / len(rows) * 100 if rows else 0
    print(f"corpus coverage: {len(exercised)}/{len(rows)} rows ({cov:.0f}%)")
    unex = sorted(set(rows) - exercised)
    if unex:
        print(f"  rows not yet exercised ({len(unex)}): {', '.join(unex[:12])}"
              + (" ..." if len(unex) > 12 else ""))
    print(f"\nERRORS: {len(rep.errors)}")
    for qid, chk, m in rep.errors:
        print(f"  [{chk}] {qid}: {m}")
    print(f"WARNINGS: {len(rep.warnings)}")
    for qid, chk, m in rep.warnings:
        print(f"  [{chk}] {qid}: {m}")
    return 1 if rep.errors else 0


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    sys.exit(validate(args[0] if args else os.path.join(HERE, "qa_pairs_seed.csv"),
                      strict="--strict" in sys.argv))
