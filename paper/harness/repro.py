"""Cross-run reproducibility (Provenance Before Prose's stress test): run the same cases with
sampling and several seeds, then ask how often the evidence-bearing content stays the same.

    for s in 0 1 2 3 4; do rag-agent/.venv/bin/python -I paper/harness/run.py --backend openai \\
        --model gemma4-e2b --temperature 0.7 --seed $s --split dev --variants advisor,audit,claim_locked,full; done
    rag-agent/.venv/bin/python -I paper/harness/repro.py runs/gemma4-e2b_t0.7_s{0,1,2,3,4}/en

For each case and variant, the "content key" of an answer is (decision, products named,
amounts stated). Reported per variant: the share of cases whose key is identical in every
run, and the mean share of runs that agree with the case's most common key.
"""
import glob
import json
import os
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from metrics import AMOUNT, decision_of, mentions, western_digits  # noqa: E402


def key(answer):
    app, other = mentions(answer)
    amounts = tuple(sorted(m.group(0).replace(" ", "") for m in AMOUNT.finditer(western_digits(answer))))
    return decision_of(answer), tuple(sorted(app | other)), amounts


def main():
    runs = [os.path.join(HERE, r) if not os.path.isabs(r) else r for r in sys.argv[1:]]
    keys = defaultdict(lambda: defaultdict(list))
    for r in runs:
        for f in glob.glob(os.path.join(r, "*", "*.json")):
            j = json.load(open(f, encoding="utf-8"))
            keys[j["variant"]][j["case_id"]].append(key(j["answer"]))
    print(f"{len(runs)} runs\n\n| Variant | cases | identical in every run | mean agreement with the modal answer |")
    print("|---|---|---|---|")
    for v, cases in sorted(keys.items()):
        full = [ks for ks in cases.values() if len(ks) == len(runs)]
        if not full:
            continue
        same = sum(len(set(ks)) == 1 for ks in full) / len(full)
        agree = sum(Counter(ks).most_common(1)[0][1] / len(ks) for ks in full) / len(full)
        print(f"| {v} | {len(full)} | {same:.3f} | {agree:.3f} |")


if __name__ == "__main__":
    main()
