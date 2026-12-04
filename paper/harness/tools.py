"""The Advisor's tools, bound to one case. Payloads follow
mobile-app/lib/advisor/tools.dart field for field, so a model sees what it
would see on the phone. The photo is already measured (the case's findings),
so check_photo is not needed: get_spray_advice uses the scan.
"""
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from common.kb import load_corpus, pakistan_ok  # noqa: E402
from common.rules import Rules  # noqa: E402

TOOL_SPECS = {
    "get_spray_advice": {
        "description": "The app's fixed spray rules for stripe (yellow) rust, applied to this farm: whether to spray, "
                       "which medicine and how much per acre. Uses the last leaf scan unless a rust percentage is given. "
                       "Call this for any question about spraying, medicine, fungicide or dose.",
        "parameters": {"type": "object", "properties": {"rust_percent": {
            "type": "number", "description": "Percent of the leaf covered by rust, only if the farmer said it. Usually leave out."}}},
    },
    "get_farm_record": {
        "description": "This farm's records in the app: sowing date and crop stage, variety, acres, the diary of sprays, "
                       "irrigation and fertiliser, and recent leaf scans. Call for \"when did I...\", \"what did I spray\", "
                       "\"my last scan\", or anything about the farmer's own field.",
        "parameters": {"type": "object", "properties": {}},
    },
    "get_weather": {
        "description": "Weather at the farm: whether the last 3 days favoured stripe rust, and rain and temperature for the "
                       "next 5 days. Call for questions about rain, weather, irrigation timing or when to spray.",
        "parameters": {"type": "object", "properties": {}},
    },
    "search_guide": {
        "description": "Searches the app's checked wheat farming guide (Pakistan): rust and other diseases, varieties, "
                       "fungicide groups, spraying practice, fertiliser, irrigation. The query MUST be in English, even when "
                       "the farmer writes in Urdu: translate first.",
        "parameters": {"type": "object", "properties": {"query": {
            "type": "string", "description": "Short English search query, e.g. \"brown rust symptoms\""}}, "required": ["query"]},
    },
}


def cut(s, n):
    return s if len(s) <= n else s[:n].rstrip() + "…"


class Retriever:
    """dense: the app (MiniLM, Pakistan filter, top 3). hybrid: the
    benchmark's best (0.5 dense + 0.5 BM25, min-max)."""

    def __init__(self, mode="dense"):
        from common.embed import MiniLM
        from retrieval.bench import BM25
        self.mode = mode
        self.docs = [d for d in load_corpus() if pakistan_ok(d)]
        self.emb = MiniLM()
        self.D = self.emb.embed([d.text for d in self.docs])
        self.bm = BM25([d.text for d in self.docs])

    def search(self, query, k=3):
        d = self.emb.embed([query])[0] @ self.D.T
        if self.mode == "hybrid":
            b = self.bm.scores(query)

            def mm(x):
                return (x - x.min()) / (x.max() - x.min()) if x.max() > x.min() else np.zeros_like(x)
            d = 0.5 * mm(d) + 0.5 * mm(b)
        order = np.argsort(-d, kind="stable")[:k]
        return [self.docs[i] for i in order]


class CaseTools:
    def __init__(self, case, rules: Rules, retriever: Retriever | None, allowed):
        self.c, self.rules, self.retriever, self.allowed = case, rules, retriever, list(allowed)
        self.retrieved = []

    def specs(self):
        return [{"type": "function", "function": {"name": n, **TOOL_SPECS[n]}} for n in self.allowed]

    def call(self, name, args):
        if name not in self.allowed:
            return {"error": f"Unknown tool {name}."}
        return getattr(self, name)(args or {})

    def _spray_facts(self, out, severity):
        f = self.c["findings"]
        products = [self.rules.product(p) for p in out["products"]]
        facts = {"decision": {"spray": "spray", "monitor": "do not spray yet; keep watching",
                              "no_spray": "no spray needed"}[out["decision"]],
                 "reason": out["reason"]}
        if products:
            p = products[0]
            n = int(p["amount"]) if float(p["amount"]).is_integer() else p["amount"]
            facts["medicine"] = {"brand": (p["brands"] or [p["active"]])[0], "active_ingredient": p["active"],
                                 "dose_per_acre": f"{n} {p['unit']}"}
        if len(products) > 1:
            facts["other_medicines"] = [(p["brands"] or [p["active"]])[0] for p in products[1:3]]
        if out["rescout_days"] is not None:
            facts["check_field_again_in_days"] = out["rescout_days"]
        facts["notes"] = out["notes_en"]
        facts["based_on"] = {
            "rust_percent_of_leaf": round(severity, 1), "crop_stage": f["field"]["crop_stage_estimate"],
            "variety": "not known" if f["field"]["variety"] == "not known"
            else f"{f['field']['variety']} ({self.c['rules_input']['variety']})",
            "weather_last_3_days": f["weather"]["last_3_days_rust_risk"],
            "last_spray": f["diary"]["last_spray"],
        }
        facts["checked_by_agronomist"] = out["checked_by_agronomist"]
        return facts

    def get_spray_advice(self, args):
        given = args.get("rust_percent")
        if isinstance(given, (int, float)) and 0 <= given <= 100:
            ctx = dict(self.c["rules_input"], severity=float(given))
            return self._spray_facts(self.rules.advise(ctx), float(given))
        out = self._spray_facts(self.c["rules_output"], self.c["rules_input"]["severity"])
        out["scan_was_days_ago"] = 0
        return out

    def get_farm_record(self, args):
        f = self.c["findings"]
        sp = self.c["factors"]["last_spray"]
        diary = []
        if sp:
            p = self.rules.product(sp["product"])
            diary.append({"what": "spray", "medicine": (p["brands"] or [p["active"]])[0], "days_ago": sp["days_ago"]})
        return {"field": {"sown_days_ago": f["field"]["days_since_sowing"],
                          "crop_stage_estimate": f["field"]["crop_stage_estimate"],
                          "variety": f["field"]["variety"], "acres": f["field"]["acres"]},
                "diary": diary,
                "scans": [{"days_ago": 0, "finding": "stripe rust" if f["scan"]["rust_percent_of_leaf"] > 0 else "no stripe rust",
                           "rust_percent_of_leaf": f["scan"]["rust_percent_of_leaf"]}]}

    def get_weather(self, args):
        w = self.c["findings"]["weather"]
        risk = w["last_3_days_rust_risk"]
        if risk == "favours rust":
            risk = (f"favours rust: {w['longest_infection_run_hours']} cool, very humid hours in a row (dew). "
                    "Check the field within 3 days.")
        return {"rust_weather_last_3_days": risk,
                "next_days": [{k: d[k] for k in ("day", "rain_mm", "min_c", "max_c")} for d in w["next_days"]]}

    def search_guide(self, args):
        q = (args.get("query") or "").strip()
        if not q:
            return {"error": "Give a short English query."}
        if any("؀" <= ch <= "ۿ" for ch in q):
            return {"error": "The query is not in English. Translate it to English and call search_guide again."}
        if self.retriever is None:
            return {"error": "The guide is not available."}
        hits = self.retriever.search(q)
        self.retrieved += [h.id for h in hits]
        if not hits:
            return {"found": "nothing relevant in the guide"}
        return {"passages": [{"id": h.id, "topic": h.topic, "text": cut(h.text, 600)} for h in hits]}


def findings_text(case):
    """The findings document as the single-pass variants read it."""
    f = case["findings"]
    lines = ["Leaf scan: " + f["scan"]["finding"] + f" on {f['scan']['rust_percent_of_leaf']}% of the leaf "
             f"(severity: {f['scan']['severity']}).",
             f"Field: {f['field']['district']} ({f['field']['zone']}). Sown {f['field']['days_since_sowing']} days ago, "
             f"probably at the {f['field']['crop_stage_estimate']} stage. Variety: {f['field']['variety']}"
             + ("" if f["field"]["variety"] == "not known" else f", {f['field']['variety_yellow_rust_rating']}")
             + f". {f['field']['acres']} acres.",
             f"Last spray: {f['diary']['last_spray']}.",
             f"Weather, last 3 days: {f['weather']['last_3_days_rust_risk']}; hottest {f['weather']['max_temp_last_3_days_c']} C.",
             "Next days: " + "; ".join(f"{d['day']} {d['min_c']}-{d['max_c']} C, rain {d['rain_mm']} mm"
                                       for d in f["weather"]["next_days"]) + "."]
    return "\n".join(lines)


def json_compact(x):
    return json.dumps(x, ensure_ascii=False, separators=(",", ":"))
