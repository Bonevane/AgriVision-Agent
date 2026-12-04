"""Reads a returned review workbook and records the expert's verdicts.

    rag-agent/.venv/bin/python rag-agent/Dataset/rag_v4/review/import_review.py RETURNED.xlsx

Writes:
  eval/signoff.csv          one row per Q&A pair with a verdict. Pairs marked
                            Correct get verified_by / verified_date; qa_source.py
                            merges this file when it regenerates qa_pairs.csv.
  review/corpus_review.csv  verdicts and comments on knowledge rows, table rows
                            and the check-first items, for us to act on.
Then run eval/qa_source.py and eval/validate_qa.py (--strict once every pair is
signed off).
"""
import csv
import os
import sys
from datetime import date

from openpyxl import load_workbook

HERE = os.path.dirname(os.path.abspath(__file__))
EVAL = os.path.join(os.path.dirname(HERE), "eval")


def rows(ws):
    it = ws.iter_rows(values_only=True)
    head = [str(h or "") for h in next(it)]
    for r in it:
        yield dict(zip(head, ["" if v is None else str(v).strip() for v in r]))


def main(path):
    wb = load_workbook(path, data_only=True)
    start = {str(r[0] or ""): r[1] for r in wb["Start here"].iter_rows(values_only=True)}
    reviewer = str(start.get("Your name") or "").strip()
    when = start.get("Date reviewed") or date.today().isoformat()
    when = when.date().isoformat() if hasattr(when, "date") else str(when)
    if not reviewer:
        sys.exit("The reviewer's name on 'Start here' is empty; nothing was imported.")

    signoff = []
    for r in rows(wb["Q&A pairs"]):
        verdict = r.get("Verdict", "")
        if not verdict:
            continue
        ok = verdict == "Correct"
        signoff.append({"qid": r["Id"], "verdict": verdict, "verified_by": reviewer if ok else "",
                        "verified_date": when if ok else "", "comment": r.get("Comment or correction", "")})
    with open(os.path.join(EVAL, "signoff.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=["qid", "verdict", "verified_by", "verified_date", "comment"])
        w.writeheader()
        w.writerows(signoff)

    corpus = []
    for name in ("Check first", "Knowledge base", "Dose table", "Variety tables"):
        for r in rows(wb[name]):
            if r.get("Verdict") or r.get("Comment or correction"):
                corpus.append({"sheet": name, "id": r.get("Id") or r.get("#"), "verdict": r.get("Verdict", ""),
                               "comment": r.get("Comment or correction", ""), "reviewer": reviewer, "date": when})
    with open(os.path.join(HERE, "corpus_review.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=["sheet", "id", "verdict", "comment", "reviewer", "date"])
        w.writeheader()
        w.writerows(corpus)

    ok = sum(1 for s in signoff if s["verdict"] == "Correct")
    print(f"{reviewer}, {when}: {ok} Q&A pairs signed off, {len(signoff) - ok} with changes or doubts; "
          f"{len(corpus)} knowledge-base notes. Now run eval/qa_source.py.")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
