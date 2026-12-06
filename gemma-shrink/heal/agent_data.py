"""Render agent_capture.py's recorded model calls as chat-template text for heal.py:
data/agent_en.{train,eval}.jsonl and data/agent_ur.{train,eval}.jsonl ({"text": ...}), each the
tools, the conversation so far and the teacher's reply (a tool call or an answer). Eval holds out
whole farms (every 10th case), so no farm is in both splits.

    python agent_data.py --hf HF_DIR agent_calls.jsonl data/
"""
import argparse
import json
import os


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
    for line in open(a.calls, encoding="utf-8"):
        d = json.loads(line)
        case, _, lang, _ = d["tag"].rstrip("#").split("/")
        split = "eval" if int(case[1:]) % 10 == 0 else "train"
        if not (d["reply"]["text"] or d["reply"]["tool_calls"]):
            continue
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
    print("AGENT_DATA_DONE")


if __name__ == "__main__":
    main()
