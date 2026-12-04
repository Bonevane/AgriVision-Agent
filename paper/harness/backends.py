"""Model backends.

openai    any OpenAI-compatible chat endpoint with tool calling: Ollama
          (http://localhost:11434/v1), LM Studio, llama.cpp's llama-server,
          vLLM, or a hosted API. Tool calls use the native `tools` field;
          --tool-mode json switches to a prompt protocol for models whose
          server has no tool support (Gemma 3 on Ollama, for one).
scripted  no model: calls the tools a careful advisor would, then writes the
          answer from what they returned. Only for checking the harness end to
          end; its scores are not results.

Every backend returns {"text", "tool_calls": [{"name", "args"}], "usage"}.
"""
import json
import re
import time
import urllib.request


class OpenAICompat:
    def __init__(self, base_url, model, api_key="none", tool_mode="native", timeout=600, seed=0):
        self.url = base_url.rstrip("/") + "/chat/completions"
        self.model, self.key, self.tool_mode, self.timeout, self.seed = model, api_key, tool_mode, timeout, seed
        self.name = model

    def chat(self, messages, tools=None, temperature=0.0, max_tokens=512, json_mode=False):
        msgs = messages
        if tools and self.tool_mode == "json":
            msgs = _json_protocol(messages, tools)
        body = {"model": self.model, "messages": msgs, "temperature": temperature, "max_tokens": max_tokens,
                "seed": self.seed}
        if tools and self.tool_mode == "native":
            body["tools"] = tools
        if json_mode:
            body["response_format"] = {"type": "json_object"}
        req = urllib.request.Request(self.url, json.dumps(body).encode(), {
            "Content-Type": "application/json", "Authorization": f"Bearer {self.key}"})
        t0 = time.time()
        with urllib.request.urlopen(req, timeout=self.timeout) as r:
            j = json.load(r)
        m = j["choices"][0]["message"]
        text = _strip_think(m.get("content") or "")
        calls = []
        for tc in m.get("tool_calls") or []:
            a = tc["function"].get("arguments") or "{}"
            try:
                a = json.loads(a) if isinstance(a, str) else a
            except json.JSONDecodeError:
                a = {"_unparsed": a}
            calls.append({"name": tc["function"]["name"], "args": a, "id": tc.get("id")})
        if tools and self.tool_mode == "json" and not calls:
            calls = _parse_json_calls(text)
            if calls:
                text = ""
        return {"text": text, "tool_calls": calls, "usage": j.get("usage", {}), "seconds": time.time() - t0,
                "raw_message": m}


def _strip_think(s):
    return re.sub(r"<think>.*?</think>", "", s, flags=re.S).strip()


def _json_protocol(messages, tools):
    desc = "\n".join(f"- {t['function']['name']}: {t['function']['description']} Parameters: "
                     f"{json.dumps(t['function']['parameters'].get('properties', {}))}" for t in tools)
    extra = ("\n\nTools you can call:\n" + desc + "\nTo call tools, reply with ONLY a JSON object "
             '{"tool_calls": [{"name": "...", "args": {...}}]} and nothing else. Otherwise reply with the answer.')
    out = [dict(messages[0], content=messages[0]["content"] + extra)]
    for m in messages[1:]:
        if m["role"] == "tool":
            out.append({"role": "user", "content": f"[{m.get('name', 'tool')} returned] {m['content']}"})
        elif m["role"] == "assistant" and m.get("tool_calls"):
            out.append({"role": "assistant", "content": json.dumps({"tool_calls": [
                {"name": c["function"]["name"], "args": json.loads(c["function"]["arguments"])} for c in m["tool_calls"]]})})
        else:
            out.append(m)
    return out


def _parse_json_calls(text):
    m = re.search(r"\{.*\}", text, re.S)
    if not m:
        return []
    try:
        j = json.loads(m.group(0))
    except json.JSONDecodeError:
        return []
    return [{"name": c.get("name"), "args": c.get("args") or {}} for c in j.get("tool_calls", []) if c.get("name")]


class Scripted:
    """Deterministic stand-in for checking the plumbing."""
    name = "scripted"

    def chat(self, messages, tools=None, temperature=0.0, max_tokens=512, json_mode=False):
        names = [t["function"]["name"] for t in (tools or [])]
        called = {m.get("name") for m in messages if m["role"] == "tool"}
        want = [n for n in ("get_spray_advice", "get_weather", "search_guide") if n in names and n not in called]
        if want and not called:
            return {"text": "", "tool_calls": [{"name": n, "args": {"query": "stripe rust spray threshold"} if n == "search_guide" else {}}
                                               for n in want], "usage": {}, "seconds": 0}
        ctx = " ".join(m["content"] for m in messages if m["role"] in ("tool", "user"))
        if json_mode:
            d = re.search(r'"decision":"([^"]+)"', ctx)
            dec = {"spray": "spray", "no spray needed": "no_spray"}.get(d.group(1) if d else "", "monitor")
            b = re.search(r'"brand":"([^"]+)".*?"dose_per_acre":"([^"]+)"', ctx)
            return {"text": json.dumps({"decision": dec, "product": b.group(1) if b else None,
                                        "dose_per_acre": b.group(2) if b else None, "check_again_days": 7,
                                        "reasons": ["from the tools"], "cautions": [], "sources": []}),
                    "tool_calls": [], "usage": {}, "seconds": 0}
        d = re.search(r'"decision":"([^"]+)"', ctx)
        if d:
            words = {"spray": "spray", "monitor": "do not spray yet; keep watching", "no_spray": "no spray needed"}
            text = f"The app's rules say: {words.get(d.group(1), d.group(1))}."
            b = re.search(r'"brand":"([^"]+)".*?"dose_per_acre":"([^"]+)"', ctx)
            if b:
                text += f" Use {b.group(1)}, {b.group(2)} per acre."
        elif re.search(r"no stripe rust", ctx):
            text = "No rust was found. No spray is needed; check the field again in a few days."
        else:
            text = "There is some stripe rust. Check the field again within a week and ask your agriculture officer."
        return {"text": text, "tool_calls": [], "usage": {}, "seconds": 0}


class LiteRT:
    """The phone's own model file through Google's LiteRT-LM Python runtime (litert-lm-api,
    macOS arm64 / Linux / Android wheels): same .litertlm, same chat template, native tool
    calls, as flutter_gemma on the phone. Each call rebuilds the conversation from the
    messages (the harness is stateless), so prefill is repeated; fine off-device.

        ~/models/litert-venv/bin/python -I paper/harness/run.py --backend litert \\
            --model ~/models/gemma4/gemma-4-E2B-it.litertlm --split dev
    """

    def __init__(self, model_path, seed=0, max_num_tokens=4096, threads=8):
        import os
        import litert_lm
        self.lm = litert_lm
        self.engine = litert_lm.Engine(os.path.expanduser(model_path),
                                       backend=litert_lm.Backend.CPU(thread_count=threads),
                                       max_num_tokens=max_num_tokens)
        self.seed = seed
        self.name = os.path.basename(model_path).replace(".litertlm", "")

    def _tools(self, tools):
        lm = self.lm

        class SpecTool(lm.Tool):
            def __init__(self, spec):
                self.spec = spec

            def get_tool_description(self):
                return self.spec

            def execute(self, param):
                raise RuntimeError("tools are run by the harness")
        return [SpecTool(t) for t in tools or []]

    @staticmethod
    def _convert(messages):
        out = []
        for m in messages:
            if m["role"] == "tool":
                try:
                    resp = json.loads(m["content"])
                except (json.JSONDecodeError, TypeError):
                    resp = m["content"]
                item = {"type": "tool_response", "name": m.get("name", ""), "response": resp}
                if out and out[-1]["role"] == "tool":
                    out[-1]["content"].append(item)
                else:
                    out.append({"role": "tool", "content": [item]})
            elif m["role"] == "assistant" and m.get("tool_calls"):
                out.append({"role": "assistant", "tool_calls": [
                    {"type": "function", "function": {"name": c["function"]["name"],
                                                      "arguments": json.loads(c["function"]["arguments"] or "{}")}}
                    for c in m["tool_calls"]]})
            else:
                out.append({"role": m["role"], "content": m["content"] or ""})
        return out

    def chat(self, messages, tools=None, temperature=0.0, max_tokens=512, json_mode=False):
        lm = self.lm
        system = "\n".join(m["content"] for m in messages if m["role"] == "system")
        rest = self._convert([m for m in messages if m["role"] != "system"])
        history, last = rest[:-1], rest[-1]
        sampler = lm.SamplerConfig(top_k=1, temperature=0.0, seed=self.seed) if not temperature else \
            lm.SamplerConfig(top_k=40, top_p=0.95, temperature=temperature, seed=self.seed)
        t0 = time.time()
        conv = self.engine.create_conversation(messages=history, tools=self._tools(tools), automatic_tool_calling=False,
                                               system_message=system or None, sampler_config=sampler,
                                               max_output_tokens=max_tokens)
        try:
            msg = conv.send_message(last).to_json()
        finally:
            conv.close()
        text = "".join(c.get("text", "") for c in (msg.get("content") or []) if isinstance(c, dict)) \
            if isinstance(msg.get("content"), list) else (msg.get("content") or "")
        calls = [{"name": c["function"]["name"], "args": c["function"].get("arguments") or {}, "id": c.get("id")}
                 for c in msg.get("tool_calls", [])]
        return {"text": _strip_think(text), "tool_calls": calls, "usage": {}, "seconds": time.time() - t0,
                "raw_message": msg}
