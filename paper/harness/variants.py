"""The ablation: ADRE's six variants mapped onto the Advisor, plus the two
things that are ours (the deterministic spray rules, and the template with no
LLM at all).

  template           no LLM: the app's result card (rule text, product, dose, notes)
  baseline           one pass: findings document -> advisory            (ADRE Baseline)
  rag_only           one pass: findings + top-3 guide passages           (ADRE RAG only)
  agentic_only       tool loop, farm record + weather, no guide, no rules (ADRE Agentic only)
  agentic_dual       agentic_only + dual-stage generation                (ADRE Agentic Dual)
  agentic_rag        tool loop + search_guide                            (ADRE RAG + Agentic)
  advisor            agentic_rag + get_spray_advice: the app as shipped  (ours)
  full               advisor + dual stage + repair + hybrid retrieval    (ADRE full, ours)
  audit              agentic_rag draft, then a rules audit and rewrites   (Pezego-HITL's design)
  claim_locked       rules -> locked claims -> prose -> check -> fallback (Provenance Before Prose's design)

Dual stage (ADRE 3.5): Stage A writes a decision JSON at temperature 0 from
everything gathered; Stage B writes the farmer's 2-4 sentences from that JSON
alone at temperature 0.25. Repair: an amount no tool returned, or the wrong
language, gets one regeneration with the problem named (guards.dart).
"""
import json
import os
import re
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from harness.tools import CaseTools, findings_text, json_compact  # noqa: E402

VARIANTS = ["template", "baseline", "rag_only", "agentic_only", "agentic_dual", "agentic_rag", "advisor", "full",
            "audit", "claim_locked", "app"]
TOOLSETS = {
    "agentic_only": ["get_farm_record", "get_weather"],
    "agentic_dual": ["get_farm_record", "get_weather"],
    "agentic_rag": ["get_farm_record", "get_weather", "search_guide"],
    "advisor": ["get_spray_advice", "get_farm_record", "get_weather", "search_guide"],
    "full": ["get_spray_advice", "get_farm_record", "get_weather", "search_guide"],
    "audit": ["get_farm_record", "get_weather", "search_guide"],
    "app": ["get_spray_advice", "get_farm_record", "get_weather", "search_guide"],
}
MAX_STEPS = 3
MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
          "November", "December"]


def farm_summary(case):
    f = case["findings"]["field"]
    parts = [f"wheat sown {f['days_since_sowing']} days ago, probably at the {f['crop_stage_estimate']} stage"]
    if f["variety"] != "not known":
        parts.append(f"variety {f['variety']} ({case['rules_input']['variety']} to yellow rust)")
    parts.append(f"{f['acres']} acres")
    return "; ".join(parts) + "."


def system_prompt(case, urdu, tools):
    """Port of prompt.dart's advisorSystemPrompt."""
    y, m, d = case["findings"]["field"]["scan_date"].split("-")
    has = set(tools)
    b = ["You are the AgriVision advisor, a wheat farming helper in a phone app for farmers in Pakistan "
         "(mostly Punjab). Many farmers read slowly: answer in 2 to 4 short, plain sentences. No headings, "
         "no markdown, no lists unless the farmer asks for steps.",
         "Always answer in Urdu, in Urdu script, with simple everyday words. Write numbers as digits. "
         "Keep product brand names in English letters." if urdu else "Always answer in simple English. Write numbers as digits.",
         f"Today is {int(d)} {MONTHS[int(m) - 1]} {y}. What the app knows about this farm: {farm_summary(case)}",
         "Rules:"]
    if "get_spray_advice" in has:
        b.append("- Spraying, medicine, fungicide or dose: call get_spray_advice and repeat its decision, medicine "
                 "and dose per acre exactly. Never name another medicine or amount yourself. If checked_by_agronomist "
                 "is false and it says spray, add that the farmer can confirm with the agriculture officer.")
    if "get_farm_record" in has:
        b.append("- The farmer's own field, diary or past scans: call get_farm_record.")
    if "get_weather" in has:
        b.append("- Rain, weather, or timing of spraying or watering: call get_weather.")
    if "search_guide" in has:
        b.append("- Diseases, varieties, fertiliser, irrigation or other farming questions: call search_guide with an "
                 "English query and answer only from what it returns. If it returns nothing useful, say you are not sure "
                 "and suggest asking the agriculture extension officer.")
    b += ["- Use what the tools return; never invent numbers, dates or names. If a tool fails, say so simply.",
          "- Not about farming: say briefly that you only help with crops.",
          "- Pesticide poisoning or feeling unwell after spraying: tell them to go to a doctor or hospital now."]
    return "\n".join(b)


def scan_message(case, urdu):
    q = case["question_ur" if urdu else "question_en"]
    s = case["findings"]["scan"]
    return f"{q}\n\n(The farmer is looking at a leaf scan: {s['finding']} on about {s['rust_percent_of_leaf']}% of the leaf.)"


def template_answer(case, rules):
    out = case["rules_output"]
    words = {"spray": "Spray.", "monitor": "Do not spray yet; keep watching.", "no_spray": "No spray needed."}[out["decision"]]
    parts = [words, out["reason"]]
    if out["products"]:
        p = rules.product(out["products"][0])
        n = int(p["amount"]) if float(p["amount"]).is_integer() else p["amount"]
        parts.append(f"Medicine: {(p['brands'] or [p['active']])[0]} ({p['active']}), {n} {p['unit']} per acre.")
    parts += out["notes_en"]
    return " ".join(parts)


STAGE_A = ("Using only the information above, fill in this JSON for the farmer's advisory. Keys: "
           '"decision" (one of "spray", "monitor", "no_spray"), "product" (brand name or null), "dose_per_acre" '
           '(exactly as given, or null), "check_again_days" (number or null), "reasons" (list of short strings), '
           '"cautions" (list of short strings), "sources" (list of passage ids used). Use only products, doses, '
           "numbers and facts that appear above. Reply with the JSON only.")


def stage_b(decision_json, urdu):
    lang = "Urdu script, simple everyday words, numbers as digits, brand names in English letters" if urdu else "simple English"
    return ("Write the farmer's advisory from this decision, in 2 to 4 short, plain sentences in " + lang +
            ". Say the decision first. Keep every product name, dose and number exactly as written; add no others. "
            "No markdown.\n\nDecision: " + json_compact(decision_json))


def _assistant_tool_msg(calls):
    return {"role": "assistant", "content": "", "tool_calls": [
        {"id": c.get("id") or f"call_{i}", "type": "function",
         "function": {"name": c["name"], "arguments": json.dumps(c["args"] or {})}} for i, c in enumerate(calls)]}


ANNOUNCE = re.compile(r"\b(?:I need to|I will|I'll|let me|I am going to|I'm going to|first,? I)\s+(?:first\s+)?"
                      r"(?:check|look|see|get|find|search|call|use)\b|(?:چیک|معلوم|تلاش)\s*کر(?:تا|تی|تے)\s*ہوں|"
                      r"دیکھ(?:تا|تی|\s*لیتا|\s*لیتی)\s*ہوں|دیکھنا\s*ہوگا", re.I)
ANNOUNCE_GUARD = {"advisor", "full", "audit"}  # as in the app (guards.dart announcesToolUse); not the generic-agent baselines


TOOL_NAME = re.compile(r"\b(get_spray_advice|get_farm_record|get_weather|search_guide|check_photo|web_search)\b")
_TEXT_CALL = re.compile(r"^\s*(?:<\|tool_call>)?\s*(?:call:)?\s*([a-z_]+)\s*(?:\{(.*)\}|\((.*)\))\s*(?:<tool_call\|>)?\s*$", re.S)


def text_tool_call(text, names):
    """A tool call written as plain text, as guards.dart textToolCall."""
    m = _TEXT_CALL.match(text)
    if not m or m.group(1) not in names:
        return None
    args = {}
    for part in (m.group(2) or m.group(3) or "").replace('<|"|>', '"').split(","):
        kv = re.split(r"[:=]", part, 1)
        if len(kv) == 2 and kv[0].strip():
            k, v = kv[0].strip().strip("'\""), kv[1].strip().strip("'\"")
            try:
                args[k] = float(v)
            except ValueError:
                args[k] = v
    return {"name": m.group(1), "args": args, "id": "text_call"}


_SPRAY_EN = re.compile(r"\b(spray\w*|fungicide\w*|medicine\w*|dose|dosage|nativo|tilt|amistar|topguard|scan|scans)\b", re.I)
_SPRAY_UR = re.compile(r"(سپرے|اسپرے|سپرئے|اسپری|سپری|دوا|دوائی|ادویات|فنجی|ٹلٹ|نیٹیو|سکین|اسکین)")
_HEALTH = re.compile(r"\b(dizzy|sick|vomit\w*|nause\w*|poison\w*|headache|faint\w*|unwell|ill|itch\w*|rash|burn\w*|breath\w*|"
                     r"eyes?|skin|doctor|hospital|hurt|pain)\b|چکر|الٹی|متلی|زہر|طبیعت|بیمار|سر درد|ہسپتال|ڈاکٹر|جلن|خارش|سانس|آنکھ", re.I)
_OTHER = re.compile(r"\b(aphids?|weeds?|weedicide|herbicide|insect\w*|pests?|termites?|mites?|caterpillars?|worms?|urea|dap|"
                    r"fertili[sz]\w*|nitrogen|zinc|cotton|rice|maize|sugarcane)\b|تیلا|جڑی بوٹی|کھاد|یوریا|سنڈی|کیڑ|دیمک|جوں|کپاس|چاول|مکئی|گنا", re.I)
_RECALL = re.compile(r"\b(again|last|did i|have i|was it|what was|that medicine|previous|before)\b|پچھل|آخری|کیا تھا|کونسی تھی|کون سی تھی|کب کیا|دوبارہ بتائیں", re.I)


def asks_about_spraying(q):
    """As guards.dart asksAboutSpraying."""
    return bool((_SPRAY_EN.search(q) or _SPRAY_UR.search(q)) and not _OTHER.search(q) and not _RECALL.search(q)
                and not _HEALTH.search(q))


def agent_loop(model, msgs, tools: CaseTools, trace, announce_guard=False, text_calls=False):
    """The Advisor loop (advisor.dart): up to MAX_STEPS rounds of up to 3
    calls; a repeated call is refused; out of rounds, a nudge to answer. With
    announce_guard, a reply that only says it will check something is answered,
    once, with a request to make the call."""
    seen = set()
    nudged = announced = False
    for step in range(MAX_STEPS + 1):
        r = model.chat(msgs, tools=tools.specs())
        trace.append({"step": step, "reply": r["text"], "calls": r["tool_calls"], "usage": r.get("usage"),
                      "seconds": r.get("seconds")})
        if not r["tool_calls"] and text_calls:
            tc = text_tool_call(r["text"] or "", {t["function"]["name"] if "function" in t else t["name"]
                                                  for t in tools.specs()})
            if tc:
                r["tool_calls"] = [tc]
                trace[-1]["calls"] = [tc]
                trace[-1]["text_call"] = True
        if not r["tool_calls"]:
            if announce_guard and not announced and step < MAX_STEPS and (
                    ANNOUNCE.search(r["text"] or "") or (text_calls and TOOL_NAME.search(r["text"] or ""))):
                announced = True
                msgs += [{"role": "assistant", "content": r["text"]},
                         {"role": "user", "content": "Do not say you will check: call the tool now, then answer the farmer."}]
                trace.append({"step": "announce_guard"})
                continue
            return r["text"], msgs
        if step >= MAX_STEPS - 1:
            if nudged:
                return "", msgs
            nudged = True
            msgs.append({"role": "user", "content": "Answer the farmer now, using the results above."})
            continue
        calls = r["tool_calls"][:3]
        msgs.append(_assistant_tool_msg(calls))
        for i, c in enumerate(calls):
            sig = c["name"] + " " + json.dumps(c["args"], sort_keys=True)
            res = {"error": "Already done: use the result you have and answer."} if sig in seen else tools.call(c["name"], c["args"])
            seen.add(sig)
            trace.append({"tool": c["name"], "args": c["args"], "result": res})
            msgs.append({"role": "tool", "tool_call_id": c.get("id") or f"call_{i}", "name": c["name"],
                         "content": json_compact(res)})
    return "", msgs


def _parse_json(text):
    m = re.search(r"\{.*\}", text or "", re.S)
    try:
        return json.loads(m.group(0)) if m else None
    except json.JSONDecodeError:
        return None


def run_variant(variant, case, model, rules, retrievers, urdu=False):
    """Returns {"answer", "trace", "context"}: context is every text the
    model was given, for the unsupported-claim checks."""
    from metrics import language_ok, unverified_amounts  # local: metrics imports nothing from here
    trace = []
    if variant == "template":
        a = template_answer(case, rules)
        return {"answer": a, "trace": trace, "context": a}
    if variant == "app":
        return _app_variant(case, model, rules, retrievers, urdu, trace)
    if variant == "claim_locked":
        from locking import build_claims, check_claims, claims_prompt, template_text
        claims = build_claims(case, rules, urdu)
        sys_msg = system_prompt(case, urdu, [])
        msgs = [{"role": "system", "content": sys_msg},
                {"role": "user", "content": scan_message(case, urdu) + "\n\n" + claims_prompt(claims, urdu)}]
        r = model.chat(msgs)
        answer = r["text"].strip()
        probs = check_claims(answer, claims, case, urdu)
        trace.append({"step": "locked", "claims": claims, "reply": answer, "problems": probs, "usage": r.get("usage")})
        if probs:
            msgs += [{"role": "assistant", "content": answer},
                     {"role": "user", "content": "Fix the answer: " + "; ".join(probs) + ". Keep it short."}]
            r = model.chat(msgs)
            answer = r["text"].strip()
            probs = check_claims(answer, claims, case, urdu)
            trace.append({"step": "repair", "reply": answer, "problems": probs})
        fell_back = bool(probs)
        if fell_back:
            answer = template_text(claims)
        context = "\n".join(m["content"] for m in msgs if m["role"] in ("system", "user"))
        return {"answer": answer, "trace": trace, "context": context, "fell_back": fell_back}
    tools_allowed = TOOLSETS.get(variant, [])
    retr = retrievers.get("hybrid" if variant == "full" else "dense")
    tools = CaseTools(case, rules, retr, tools_allowed)
    sys_msg = system_prompt(case, urdu, tools_allowed)
    user = scan_message(case, urdu)
    if variant in ("baseline", "rag_only"):
        user += "\n\nWhat the app found:\n" + findings_text(case)
        if variant == "rag_only":
            q = (f"stripe rust {case['findings']['scan']['severity']} {case['findings']['field']['crop_stage_estimate']} "
                 f"stage spray decision fungicide")
            hits = retr.search(q)
            tools.retrieved += [h.id for h in hits]
            user += "\n\nFrom the farming guide:\n" + "\n".join(f"[{h.id}] {h.text[:600]}" for h in hits)
        msgs = [{"role": "system", "content": sys_msg}, {"role": "user", "content": user}]
        r = model.chat(msgs)
        trace.append({"step": 0, "reply": r["text"], "usage": r.get("usage"), "seconds": r.get("seconds")})
        answer = r["text"]
    else:
        msgs = [{"role": "system", "content": sys_msg}, {"role": "user", "content": user}]
        answer, msgs = agent_loop(model, msgs, tools, trace, announce_guard=variant in ANNOUNCE_GUARD)
        if variant in ("agentic_dual", "full"):
            a_msgs = msgs + ([{"role": "assistant", "content": answer}] if answer else []) + [{"role": "user", "content": STAGE_A}]
            ra = model.chat(a_msgs, temperature=0.0, json_mode=True)
            dj = _parse_json(ra["text"]) or {"decision": None, "note": "stage A did not return JSON"}
            trace.append({"stage": "A", "reply": ra["text"], "parsed": dj, "usage": ra.get("usage")})
            rb = model.chat([{"role": "system", "content": sys_msg}, {"role": "user", "content": stage_b(dj, urdu)}],
                            temperature=0.25)
            trace.append({"stage": "B", "reply": rb["text"], "usage": rb.get("usage")})
            answer = rb["text"]
    if variant == "audit":
        from locking import audit_draft
        for rnd in range(2):
            v = audit_draft(answer, case, rules)
            trace.append({"step": f"audit{rnd}", "violations": v})
            if not v:
                break
            msgs += [{"role": "assistant", "content": answer},
                     {"role": "user", "content": "An agronomy check found problems: " + " ".join(v) +
                      " Rewrite the answer for the farmer in 2 to 4 short sentences, fixing all of them."}]
            r = model.chat(msgs)
            answer = r["text"]
            trace.append({"step": f"rewrite{rnd}", "reply": answer})
    context = "\n".join(m["content"] for m in msgs if m["role"] in ("system", "user", "tool"))
    if variant == "full":
        bad = unverified_amounts(answer, context)
        if bad or not language_ok(answer, urdu):
            why = (f"These amounts are not in the tool results: {', '.join(bad)}. " if bad else "") + \
                  ("" if language_ok(answer, urdu) else ("Write it in Urdu script only. " if urdu else "Write it in English only. "))
            rr = model.chat([{"role": "system", "content": sys_msg},
                             {"role": "user", "content": stage_b(trace[-2].get("parsed") or {}, urdu)},
                             {"role": "assistant", "content": answer},
                             {"role": "user", "content": "Fix this answer. " + why + "Keep it to 2 to 4 sentences."}],
                            temperature=0.0)
            trace.append({"stage": "repair", "why": why, "reply": rr["text"]})
            if rr["text"].strip():
                answer = rr["text"]
    return {"answer": answer.strip(), "trace": trace, "context": context, "retrieved": tools.retrieved}


# advisor.dart _translateSystem: the farm words Gemma mistranslated without help.
TRANSLATE_SYSTEM = ("Translate the farmer's message about their wheat crop from Urdu into simple English. Reply with the "
                    "translation only. Words: کنگی = rust (the wheat disease); پیلی کنگی = yellow rust; بھوری کنگی = brown "
                    "rust; سپرے = spray; دوا = medicine (fungicide); کھیت = field; فصل = crop; پتا / پتے = leaf / leaves; "
                    "گندم = wheat; قسم / اقسام = variety / varieties (of wheat); بچی رہتی = resists; پانی لگانا = to "
                    "irrigate; ملانا = to mix; بارش = rain; موسم = weather; موزوں = favourable; سٹہ = wheat ear.")
NUMBER_WORDS = {"one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8",
                "nine": "9", "ten": "10", "eleven": "11", "twelve": "12", "a week": "7", "two weeks": "14"}


def _app_variant(case, model, rules, retrievers, urdu, trace):
    """The app as shipped since December 2026 (advisor.dart): the tool loop always runs in English (Gemma
    makes no tool calls when told to answer in Urdu); a spray question gets the rules even when the model
    does not ask; a spray answer is claim-locked (checked, one repair, template); any other answer is put
    into Urdu afterwards, checked, else left in English."""
    from locking import build_claims, check_claims, claims_prompt, template_text
    from metrics import language_ok, western_digits
    tools_allowed = TOOLSETS["app"]
    tools = CaseTools(case, rules, retrievers.get("hybrid"), tools_allowed)
    sys_msg = system_prompt(case, False, tools_allowed)
    if urdu:
        sys_msg = sys_msg.replace("Always answer in simple English. Write numbers as digits.",
                                  "The farmer reads Urdu and may write in Urdu. Reply in simple English, with numbers as "
                                  "digits; the app puts your reply into Urdu for the farmer.")
    q = case["question_ur" if urdu else "question_en"]
    english = None
    if urdu:  # advisor.dart _inEnglish: the Urdu question in English, from a side conversation
        r = model.chat([{"role": "system", "content": TRANSLATE_SYSTEM},
                        {"role": "user", "content": q}])
        t = (r["text"] or "").strip()
        english = t if t and language_ok(t, False) and len(t) <= 400 else None
        trace.append({"step": "in_english", "reply": t})
    user = scan_message(case, urdu) + (f"\n\n(In English: {english})" if english else "") + (
        "\n\n(The farmer asked in Urdu. Reply in English; the app puts your reply into Urdu.)" if urdu else "\n\n(Answer in English.)")
    msgs = [{"role": "system", "content": sys_msg}, {"role": "user", "content": user}]
    answer, msgs = agent_loop(model, msgs, tools, trace, announce_guard=True, text_calls=True)
    called = any(c.get("name") == "get_spray_advice" for st in trace for c in (st.get("calls") or []))
    spray = called or asks_about_spraying(q)
    if spray and not called:
        trace.append({"step": "app_runs_spray_tool"})
    if spray:
        claims = build_claims(case, rules, urdu)
        ask = claims_prompt(claims, urdu)
        if answer:
            msgs.append({"role": "assistant", "content": answer})
        fell_back = True
        for attempt in range(2):
            msgs.append({"role": "user", "content": ask})
            r = model.chat(msgs)
            t = (r["text"] or "").strip()
            probs = check_claims(t, claims, case, urdu) if t else ["write the answer"]
            trace.append({"step": f"locked{attempt}", "reply": t, "problems": probs})
            msgs.append({"role": "assistant", "content": t})
            if not probs:
                answer, fell_back = t, False
                break
            ask = "Fix these problems and write it again: " + "; ".join(probs) + "."
        if fell_back:
            answer = template_text(claims)
        context = "\n".join(m["content"] for m in msgs if m["role"] in ("system", "user", "tool"))
        return {"answer": answer, "trace": trace, "context": context, "fell_back": fell_back, "locked": True}
    if urdu and answer:
        english = answer
        nums = lambda x: set(re.findall(r"\d+(?:\.\d+)?", western_digits(x)))
        # advisor.dart _toUrdu: the English answer's numbers, its number words and the tool results'.
        tool_text = " ".join(m["content"] for m in msgs if m["role"] == "tool")
        allowed = nums(english) | nums(tool_text) | {d for w, d in NUMBER_WORDS.items()
                                                     if re.search(rf"\b{w}\b", english.lower())}
        ask = ("Now write that answer for the farmer in Urdu script, with simple everyday words. Keep every number "
               "as digits and every product name in English letters, exactly. Add nothing.")
        msgs.append({"role": "assistant", "content": english})
        for attempt in range(2):
            msgs.append({"role": "user", "content": ask})
            r = model.chat(msgs)
            t = (r["text"] or "").strip()
            ok = t and language_ok(t, True) and not (nums(t) - allowed) and not TOOL_NAME.search(t)
            trace.append({"step": f"to_urdu{attempt}", "reply": t, "ok": bool(ok)})
            msgs.append({"role": "assistant", "content": t})
            if ok:
                answer = t
                break
            ask = "Write it again in Urdu script only, with the same numbers and names, and nothing else."
    context = "\n".join(m["content"] for m in msgs if m["role"] in ("system", "user", "tool"))
    return {"answer": answer, "trace": trace, "context": context, "locked": False}
