"""Python port of the app's deterministic layer, for building cases offline:

  rust_rules.dart     RustRules.advise (first matching rule wins, notes, FRAC-aware product order)
  rust_weather.dart   assessRustWeather (El Jarroudi infection-event model)
  my_field.dart       estimateCropStage (days after sowing, late-sowing factor)
  cobb_scale.dart     CobbScaleSeverity.fromRustPercentage (level only)

Reads the same mobile-app/assets/rules/rust_rules.json. Parity with the Dart
code is checked by mobile-app/test/paper_rules_parity_test.dart against
paper/cases/rule_parity.json (written by build_cases.py).
"""
import datetime as dt
import hashlib
import json
import os

from .kb import ROOT

RULES_PATH = os.path.join(ROOT, "mobile-app", "assets", "rules", "rust_rules.json")
STAGES = ["unknown", "tillering", "jointing", "flag_leaf", "heading", "grain_fill", "ripening"]
STAGE_START = [("tillering", 0), ("jointing", 65), ("flag_leaf", 90), ("heading", 105), ("grain_fill", 118),
               ("ripening", 145)]
LATE_AFTER_DEC = 10
LATE_FACTOR = 0.85
SEASON_DAYS = 185


def estimate_stage(sown: dt.date, day: dt.date):
    das = (day - sown).days
    if das < 0:
        return None
    late = (sown.month == 12 and sown.day > LATE_AFTER_DEC) or sown.month == 1
    f = LATE_FACTOR if late else 1.0
    if das > SEASON_DAYS * f:
        return None
    stage = "tillering"
    for s, start in STAGE_START:
        if das >= start * f:
            stage = s
    return stage


def stage_window(sown: dt.date, stage: str):
    """Days after sowing [first, last] that estimate_stage maps to [stage]."""
    days = [d for d in range(0, SEASON_DAYS + 1) if estimate_stage(sown, sown + dt.timedelta(d)) == stage]
    return (days[0], days[-1]) if days else None


def cobb_level(p):
    if p == 0:
        return "healthy"
    for edge, name in [(5, "trace"), (10, "very low"), (20, "low"), (40, "moderate"), (60, "high"), (80, "very high")]:
        if p < edge:
            return name
    return "severe"


def assess_weather(temp, rh, rain, t):
    """Port of assessRustWeather. Lists may hold None."""
    n = min(len(temp), len(rh), len(rain))
    if n == 0:
        return "unknown", 0, None
    run = longest = 0
    max_t = None
    for i in range(n):
        tc, h, r = temp[i], rh[i], rain[i] if rain[i] is not None else 0
        if tc is not None:
            max_t = tc if max_t is None or tc > max_t else max_t
        ok = tc is not None and h is not None and h > t["rh_min"] and t["temp_min"] <= tc <= t["temp_max"] and r <= t["rain_max_mm"]
        run = run + 1 if ok else 0
        longest = max(longest, run)
    return ("favourable" if longest >= t["min_hours"] else "unfavourable"), longest, max_t


class Rules:
    def __init__(self, path=RULES_PATH):
        raw = open(path, "rb").read()
        self.sha = hashlib.sha256(raw).hexdigest()[:12]
        self.j = json.loads(raw)
        self.rules = self.j["rules"]
        self.notes = self.j["notes"]
        self.products = self.j["products"]
        self.varieties = {v["id"]: v for v in self.j["varieties"]}
        self.weather = self.j["weather"]
        self.reviewed = bool(self.j.get("reviewed_by"))

    def resistance_for(self, key):
        if key in self.varieties:
            return self.varieties[key]["resistance"]
        return key if key in ("unknown", "susceptible", "moderate", "resistant") else "unknown"

    def product(self, pid):
        return next((p for p in self.products if p["id"] == pid), None)

    @staticmethod
    def _matches(w, c):
        if "severity_min" in w and c["severity"] < w["severity_min"]:
            return False
        if "severity_max" in w and c["severity"] > w["severity_max"]:
            return False
        if "stages" in w and c["stage"] not in w["stages"]:
            return False
        if "variety" in w and c["variety"] not in w["variety"]:
            return False
        if "weather" in w and c["weather"] not in w["weather"]:
            return False
        if "days_since_spray_max" in w and (c.get("days_since_spray") is None or c["days_since_spray"] > w["days_since_spray_max"]):
            return False
        return True

    def advise(self, c):
        """c: severity, stage, variety (resistance level), weather,
        days_since_spray (or None), last_spray_frac (list)."""
        rule = next(r for r in self.rules if self._matches(r["when"], c))
        notes = []
        products = []
        if rule["decision"] == "spray":
            notes.append("patches_only")
            notes.append("ask_officer")
            if c["stage"] in ("flag_leaf", "heading"):
                notes.append("flag_leaf")
            if c["variety"] in ("susceptible", "unknown"):
                notes.append("second_spray")
            products = list(self.products)
            last = set(c.get("last_spray_frac") or [])
            if last:
                first = [p for p in products if set(p["frac"]) - last]
                rest = [p for p in products if not set(p["frac"]) - last]
                products = first + rest
                if first and rest:
                    notes.append("rotate")
            notes.append("label")
        if c["severity"] > 0:
            notes.append("nitrogen_potash")
        if c["stage"] == "unknown" and c["severity"] > 0:
            notes.append("stage_unknown")
        sources = list(dict.fromkeys(rule["sources"] + [s for n in notes for s in self.notes[n]["sources"]]
                                     + [s for p in products for s in p["sources"]]))
        return {"rule": rule["id"], "decision": rule["decision"], "rescout_days": rule.get("rescout_days"),
                "reason": rule["en"], "reason_ur": rule.get("ur", ""), "notes": notes,
                "notes_en": [self.notes[n]["en"] for n in notes], "products": [p["id"] for p in products],
                "sources": sources, "basis": rule.get("basis"), "checked_by_agronomist": self.reviewed}
