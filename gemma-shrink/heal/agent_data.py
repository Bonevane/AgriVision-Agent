"""Render agent_capture.py's recorded model calls as chat-template text for heal.py:
data/agent_en.{train,eval}.jsonl and data/agent_ur.{train,eval}.jsonl ({"text": ...}), each the
tools, the conversation so far and the teacher's reply (a tool call or an answer). Eval holds out
whole farms (every 10th case), so no farm is in both splits.

    python agent_data.py --hf HF_DIR agent_calls.jsonl data/
"""
import argparse
import json
import os
import re

# The runtime sometimes hands back a tool call as text ("get_spray_advice{rust_percent:0.35}<tool_call|>"),
# 102 of 240 calls on the Urdu path. Rendered as text it would teach the student a call without the
# opening token; such replies become real tool calls (same rule as the app's textToolCall).
_TEXT_CALL = re.compile(r"^\s*(?:<\|tool_call>)?\s*(?:call:)?\s*([a-z_]+)\s*\{(.*)\}\s*(?:<tool_call\|>)?\s*$", re.S)


def text_call(text, names):
    m = _TEXT_CALL.match(text or "")
    if not m or m.group(1) not in names:
        return None
    args = {}
    for part in filter(None, (p.strip() for p in m.group(2).split(","))):
        k, _, v = part.partition(":")
        k, v = k.strip().strip("\"'"), v.strip().strip("\"'")
        try:
            args[k] = float(v) if "." in v else int(v)
        except ValueError:
            args[k] = v
    return {"name": m.group(1), "args": args}


def convert(messages, reply):
    msgs = []
    for m in messages:
        if m["role"] == "assistant" and m.get("tool_calls"):
            msgs.append({"role": "assistant", "content": m.get("content") or "", "tool_calls": [
                {"type": "function", "function": {"name": c["function"]["name"],
                                                  "arguments": json.loads(c["function"]["arguments"] or "{}")}}
                for c in m["tool_calls"]]})
        elif m["role"] == "tool":
            msgs.append({"role": "tool", "name": m.get("name", ""), "content": m["content"]})
        else:
            msgs.append({"role": m["role"], "content": m["content"] or ""})
    if reply["tool_calls"]:
        msgs.append({"role": "assistant", "content": reply["text"] or "", "tool_calls": [
            {"type": "function", "function": {"name": c["name"], "arguments": c["args"] or {}}}
            for c in reply["tool_calls"]]})
    else:
        msgs.append({"role": "assistant", "content": reply["text"] or ""})
    return msgs


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--hf", required=True)
    ap.add_argument("calls")
    ap.add_argument("out")
    a = ap.parse_args()
    from transformers import AutoTokenizer
    tok = AutoTokenizer.from_pretrained(a.hf)
    docs = {(lang, split): [] for lang in ("en", "ur") for split in ("train", "eval")}
    shown = 0
    fixed = 0
    for line in open(a.calls, encoding="utf-8"):
        d = json.loads(line)
        case, _, lang, _ = d["tag"].rstrip("#").split("/")
        split = "eval" if int(case[1:]) % 10 == 0 else "train"
        if not (d["reply"]["text"] or d["reply"]["tool_calls"]):
            continue
        if not d["reply"]["tool_calls"]:
            names = {t["function"]["name"] if "function" in t else t.get("name") for t in d["tools"] or []}
            tc = text_call(d["reply"]["text"], names)
            if tc:
                d["reply"] = {"text": "", "tool_calls": [tc]}
                fixed += 1
        text = tok.apply_chat_template(convert(d["messages"], d["reply"]), tools=d["tools"] or None, tokenize=False)
        docs[(lang, split)].append(text)
        if shown < 2 and d["reply"]["tool_calls"] and len(d["messages"]) > 2:
            print("=== sample", d["tag"], "\n", text[-1500:], flush=True)
            shown += 1
    for (lang, split), ds in docs.items():
        with open(os.path.join(a.out, f"agent_{lang}.{split}.jsonl"), "w", encoding="utf-8") as f:
            for t in ds:
                f.write(json.dumps({"text": t}, ensure_ascii=False) + "\n")
        print(f"agent_{lang}.{split}", len(ds), "docs", sum(len(t) for t in ds) // 1000, "k chars")
    print("text tool calls made real:", fixed)
    print("AGENT_DATA_DONE")


if __name__ == "__main__":
    main()
