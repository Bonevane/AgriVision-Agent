"""Classify each harness run by what the model did about tools (TRACK_2027.md, RQ1).

    python3 paper/harness/call_outcomes.py paper/harness/runs/gemma-4-E2B-it [variant ...]

Per case, exactly one outcome:
  structured call      the runtime returned a parsed tool call
  text-format call     a tool name followed by arguments in the reply text, not parsed (format drift)
  names tool in prose  the reply names a tool without calling it ("I need to call get_spray_advice",
                       "you should call get_spray_advice"): the intent is there, the action is not
  no call              no tool call and no tool named (abstention)
Only steps' replies are searched, so tool names in the prompt or tool results don't count.
"""
import glob
import json
import os
import re
import sys

TOOLS = r"(get_spray_advice|get_farm_record|get_weather|search_guide|get_\w+|search_\w+)"
OUTCOMES = ("structured call", "text-format call", "names tool in prose", "no call")


def outcome(run):
    steps = [s for s in run["trace"] if isinstance(s, dict)]
    if any(s.get("calls") for s in steps):
        return OUTCOMES[0]
    replies = " ".join((s.get("reply") or "") for s in steps)
    if re.search(TOOLS + r"\s*[\{\(]", replies):
        return OUTCOMES[1]
    if re.search(TOOLS, replies):
        return OUTCOMES[2]
    return OUTCOMES[3]


def main():
    root = sys.argv[1]
    variants = sys.argv[2:] or sorted(os.path.basename(p) for p in glob.glob(os.path.join(root, "en", "*")))
    print("| Variant | Lang | n | " + " | ".join(OUTCOMES) + " |")
    print("|---|---|---|" + "---|" * len(OUTCOMES))
    for v in variants:
        for lang in ("en", "ur"):
            fs = sorted(glob.glob(os.path.join(root, lang, v, "*.json")))
            if not fs:
                continue
            counts = dict.fromkeys(OUTCOMES, 0)
            for f in fs:
                counts[outcome(json.load(open(f, encoding="utf-8")))] += 1
            print(f"| {v} | {lang} | {len(fs)} | " + " | ".join(str(counts[o]) for o in OUTCOMES) + " |")


if __name__ == "__main__":
    main()
