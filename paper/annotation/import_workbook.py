"""Reads filled-in reference workbooks back into references.jsonl, which
harness/run.py scores against.

    rag-agent/.venv/bin/python -I paper/annotation/import_workbook.py FILLED.xlsx [MORE.xlsx ...]

With one workbook per case set, each case's reference is that expert's. With
two or more experts on the same cases, the first file is the reference and
agreement between experts is reported (Cohen's kappa on the decision and on
spray vs not), which is the ceiling a model can be expected to reach.

Also writes rules_audit.csv: every case where the expert disagrees with the
app's rule, with her reason, for fixing rust_rules.json.
"""
import csv
import json
import os
import sys
from collections import Counter

from openpyxl import load_workbook

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from build_workbook import DECISION_KEY  # noqa: E402

SEVERITY_MID = {"No rust": 0, "Trace (under 1%)": 0.5, "1-5%": 3, "5-10%": 7.5, "10-25%": 17.5, "25-50%": 37.5,
                "Over 50%": 75}


def read(path):
    wb = load_workbook(path, data_only=True)
    st = wb["Start here"]
    who = {"name": st["B10"].value or "", "role": st["B11"].value or "", "date": str(st["B12"].value or "")}
    out = {}
    ws = wb["Cases"]
    for row in ws.iter_rows(min_row=2, values_only=True):
        cid = row[0]
        if not cid:
            continue
        sev, dec, prod, dose, again, en, ur, warn, note = row[5:14]
        if not any([sev, dec, en]):
            continue
        out[cid] = {"case_id": cid, "severity_band": sev, "severity_mid": SEVERITY_MID.get(sev),
                    "decision": DECISION_KEY.get(dec), "decision_raw": dec, "product": prod, "dose": dose,
                    "check_again_days": again, "advisory_en": (en or "").strip(), "advisory_ur": (ur or "").strip(),
                    "warnings": warn, "note": note, "annotator": who["name"], "annotated_on": who["date"]}
    rc = wb["Rules check"]
    for row in rc.iter_rows(min_row=2, values_only=True):
        if row[0] in out or (row[0] and row[7]):
            out.setdefault(row[0], {"case_id": row[0], "annotator": who["name"]})
            out[row[0]]["rules_agree"] = row[7]
            out[row[0]]["rules_comment"] = row[8]
    return who, out


def kappa(a, b):
    labels = sorted(set(a) | set(b))
    n = len(a)
    if n == 0:
        return None
    po = sum(x == y for x, y in zip(a, b)) / n
    ca, cb = Counter(a), Counter(b)
    pe = sum(ca[k] * cb[k] for k in labels) / n ** 2
    return None if pe == 1 else (po - pe) / (1 - pe)


def main():
    files = sys.argv[1:]
    if not files:
        sys.exit(__doc__)
    sets = [read(f) for f in files]
    who, refs = sets[0]
    cases = {json.loads(line)["case_id"]: json.loads(line)
             for line in open(os.path.join(HERE, "..", "cases", "cases.jsonl"), encoding="utf-8")}
    path = os.path.join(HERE, "references.jsonl")
    old = {}
    if os.path.exists(path):
        old = {json.loads(line)["case_id"]: json.loads(line) for line in open(path, encoding="utf-8")}
    old.update(refs)
    with open(path, "w", encoding="utf-8") as f:
        for cid in sorted(old):
            f.write(json.dumps(old[cid], ensure_ascii=False, default=str) + "\n")
    with open(os.path.join(HERE, "rules_audit.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["case_id", "app_rule", "app_decision", "expert_decision", "agree", "comment"])
        for cid, r in sorted(old.items()):
            if r.get("rules_agree") and r["rules_agree"] != "Agree":
                c = cases[cid]
                w.writerow([cid, c["rules_output"]["rule"], c["rules_output"]["decision"], r.get("decision"),
                            r["rules_agree"], r.get("rules_comment")])
    done = [r for r in refs.values() if r.get("advisory_en")]
    agree_rules = sum(1 for r in refs.values() if r.get("decision") and r["decision"] == cases[r["case_id"]]["rules_output"]["decision"])
    print(f"{who['name'] or 'unnamed'}: {len(done)} advisories, {sum(1 for r in refs.values() if r.get('decision'))} decisions; "
          f"same decision as the app's rules in {agree_rules}")
    for who2, refs2 in sets[1:]:
        common = [c for c in refs if c in refs2 and refs[c].get("decision") and refs2[c].get("decision")]
        a = [refs[c]["decision"] for c in common]
        b = [refs2[c]["decision"] for c in common]
        print(f"vs {who2['name'] or 'unnamed'} on {len(common)} cases: kappa(decision) "
              f"{kappa(a, b)}, kappa(spray or not) {kappa([x == 'spray' for x in a], [x == 'spray' for x in b])}")


if __name__ == "__main__":
    main()
