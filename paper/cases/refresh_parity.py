"""Refreshes rule_parity.json after a change to rust_rules.json without rebuilding the cases.

Keeps every input in the file (the cases' inputs and the stage checks), recomputes the
rule, products and notes with the Python port, and adds a grid of inputs that reaches
every rule, note and product order. build_cases.py rewrites the file from the cases
only; run this after it.

    rag-agent/.venv/bin/python -I paper/cases/refresh_parity.py
"""
import itertools
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
from common.rules import Rules  # noqa: E402

PATH = os.path.join(HERE, "rule_parity.json")


def main():
    rules = Rules()
    items = [it for it in json.load(open(PATH)) if not it["case_id"].startswith("grid_")]
    grid = itertools.product([0, 1, 4.9, 5, 20], ["unknown", "tillering", "flag_leaf", "heading", "grain_fill"],
                             ["unknown", "susceptible", "resistant"], ["unknown", "favourable"],
                             [None, 5, 13, 14], [[], ["3"], ["11", "3"]])
    for k, (sev, stage, variety, weather, days, frac) in enumerate(grid):
        items.append({"case_id": f"grid_{k:04d}", "input": {"severity": sev, "stage": stage, "variety": variety,
                      "weather": weather, "days_since_spray": days, "last_spray_frac": frac}})
    for it in items:
        if "input" in it:
            out = rules.advise(it["input"])
            it.update(rule=out["rule"], products=out["products"], notes=out["notes"])
    json.dump(items, open(PATH, "w"), indent=1, ensure_ascii=False)
    print(len(items), "items, rules", rules.sha)


if __name__ == "__main__":
    main()
