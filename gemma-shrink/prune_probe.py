"""Quick check of a pruned decoder against the unpruned one, for ranking candidates before the
full harness and the phone evaluation: the same farm questions (English, Urdu, and tool-call
turns), greedy, and how far each answer moves.

    ~/models/litert-venv/bin/python -I gemma-shrink/prune_probe.py REF.litertlm CAND.litertlm [CAND ...]

Per candidate: exact matches, mean text similarity to the reference (difflib), Urdu answers
still in Urdu script, and tool calls still made with the same tool. Reference answers are
cached next to REF (REF.probe.json).
"""
import difflib
import json
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "paper"))
from harness.backends import LiteRT  # noqa: E402

SYSTEM = ("You are a wheat advisor for farmers in Punjab, Pakistan. Answer in 2 to 4 short, plain sentences. "
          "Write numbers as digits.")
TEXT = [
    "What causes yellow rust on wheat?",
    "My wheat leaves have yellow stripes of powder. What should I do?",
    "When should I irrigate wheat after sowing?",
    "How does cool, damp weather affect stripe rust?",
    "Which part of the wheat plant matters most for yield?",
    "Is it worth spraying wheat after flowering?",
    "What is the difference between stripe rust and leaf rust?",
    "How often should I check my field for rust?",
    "گندم کے پتوں پر پیلی دھاریاں ہیں۔ کیا کروں؟",
    "پیلی کنگی کیسے پھیلتی ہے؟",
    "گندم کو پانی کب لگاؤں؟",
    "کیا پھول آنے کے بعد سپرے کرنا چاہیے؟",
]
URDU = re.compile(r"[؀-ۿ]")
TOOLS = [
    {"name": "get_weather", "description": "Weather at the farm: rust weather in the last 3 days and the forecast.",
     "parameters": {"type": "object", "properties": {}}},
    {"name": "get_spray_advice", "description": "The app's rules: whether to spray now, and with what.",
     "parameters": {"type": "object", "properties": {}}},
    {"name": "search_guide", "description": "Search the wheat guide. The query must be in English.",
     "parameters": {"type": "object", "properties": {"query": {"type": "string"}}, "required": ["query"]}},
]
TOOLS = [{"type": "function", "function": t} for t in TOOLS]
TOOL_Q = [
    ("Will it rain this week?", "get_weather"),
    ("Should I spray my wheat now?", "get_spray_advice"),
    ("What do brown rust pustules look like?", "search_guide"),
    ("کیا مجھے ابھی سپرے کرنا چاہیے؟ (Reply in English.)", "get_spray_advice"),
]


def run(path):
    m = LiteRT(path)
    out = []
    for q in TEXT:
        r = m.chat([{"role": "system", "content": SYSTEM}, {"role": "user", "content": q}], max_tokens=160)
        out.append({"q": q, "text": r["text"]})
    for q, want in TOOL_Q:
        r = m.chat([{"role": "system", "content": SYSTEM + " Use a tool when it helps."},
                    {"role": "user", "content": q}], tools=TOOLS, max_tokens=160)
        out.append({"q": q, "want": want, "calls": [c["name"] for c in r["tool_calls"]], "text": r["text"]})
    return out


def main():
    ref_path, cands = sys.argv[1], sys.argv[2:]
    cache = os.path.splitext(os.path.expanduser(ref_path))[0] + ".probe.json"
    ref = json.load(open(cache)) if os.path.exists(cache) else run(ref_path)
    json.dump(ref, open(cache, "w"), ensure_ascii=False, indent=1)
    print("| model | same text | similarity | Urdu kept | right tool |\n|---|---|---|---|---|")
    for c in cands:
        got = run(c)
        sims = [difflib.SequenceMatcher(None, a["text"], b["text"]).ratio() for a, b in zip(ref, got) if "want" not in a]
        same = sum(a["text"] == b["text"] for a, b in zip(ref, got))
        ur = [b for b in got[:len(TEXT)] if URDU.search(b["q"])]
        ur_ok = sum(len(URDU.findall(b["text"])) > 0.5 * max(len(b["text"].replace(" ", "")), 1) for b in ur)
        tools = sum(b.get("want") in b.get("calls", []) for b in got if "want" in b)
        ref_tools = sum(a.get("want") in a.get("calls", []) for a in ref if "want" in a)
        print(f"| {os.path.basename(c)} | {same}/{len(got)} | {sum(sims) / len(sims):.2f} | {ur_ok}/{len(ur)} | "
              f"{tools}/{len(TOOL_Q)} (ref {ref_tools}) |")
        json.dump(got, open(os.path.splitext(os.path.expanduser(c))[0] + ".probe.json", "w"), ensure_ascii=False, indent=1)


if __name__ == "__main__":
    main()
