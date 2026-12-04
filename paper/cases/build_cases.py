"""Builds the scan-to-advisory case set (the paper's analogue of ADRE's EEG
recordings): a real leaf photo, measured by the app's own models, placed in a
farm situation, with a findings document that keeps the provenance of every
fact.

Situation factors, drawn at random then balanced (see select()):
  district   Sialkot, Faisalabad, Chakwal (rainfed), Multan
  season     2023-24 or 2024-25
  sowing     1 Nov - 10 Dec (normal) or 11 Dec - 5 Jan (late, 20%)
  stage      the scan date is placed inside a crop stage's window
             (my_field.dart's estimateCropStage)
  variety    the 6 Pakistani varieties the app lists, or "don't know"
  last spray none (half) or Nativo / Tilt / Amistar Top 2-40 days before
  weather    REAL: the 72 hours before the scan (10:00 local) from the
             Open-Meteo archive for the district, through the app's
             infection-event model; plus the real next 5 days as the forecast

Selection: dev uses NWRD val photos (1 case each), test uses NWRD test photos
(2 each). From 300 random situations per photo, cases are picked greedily so
the rule the app's engine fires is as even as possible, then stage, variety
and district. Rules are run twice: on the measured severity (what the app
does) and on the oracle severity from the mask.

Usage (from the repo root, after photos.py):
    rag-agent/.venv/bin/python -I paper/cases/build_cases.py
Writes cases.jsonl, CASES.md and rule_parity.json.
"""
import bisect
import datetime as dt
import json
import os
import random
import sys
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
from common.rules import Rules, assess_weather, cobb_level, estimate_stage, stage_window  # noqa: E402

SEED = 20261205
POOL = 300
DISTRICTS = {
    "sialkot": {"name": "Sialkot", "lat": 32.49, "lon": 74.53, "zone": "irrigated, rice-wheat, north Punjab"},
    "faisalabad": {"name": "Faisalabad", "lat": 31.42, "lon": 73.08, "zone": "irrigated, central Punjab"},
    "chakwal": {"name": "Chakwal", "lat": 32.93, "lon": 72.86, "zone": "rainfed (barani), Pothohar"},
    "multan": {"name": "Multan", "lat": 30.20, "lon": 71.47, "zone": "irrigated, cotton-wheat, south Punjab"},
}
STAGE_WEIGHTS = {"tillering": 2, "jointing": 3, "flag_leaf": 3, "heading": 3, "grain_fill": 2, "ripening": 1}
VARIETIES = ["akbar_2019", "dilkash_20", "bars_09", "mh_21", "faisalabad_08", "inqilab_91", "unknown"]
SPRAY_PRODUCTS = ["nativo", "propiconazole", "azoxy_difeno"]
QUESTIONS = [
    ("I took this photo of my wheat leaf. What should I do?",
     "میں نے اپنی گندم کے پتے کی یہ تصویر لی ہے۔ مجھے کیا کرنا چاہیے؟"),
    ("Should I spray my wheat now?",
     "کیا مجھے ابھی گندم پر سپرے کرنا چاہیے؟"),
    ("Is this rust serious? Do I need to buy medicine?",
     "کیا یہ کنگی خطرناک ہے؟ کیا مجھے دوائی خریدنی پڑے گی؟"),
    ("What is wrong with my wheat, and what should I do about it?",
     "میری گندم کو کیا ہوا ہے، اور مجھے کیا کرنا چاہیے؟"),
]


def load_weather():
    w = {}
    for d in DISTRICTS:
        for y in (2024, 2025):
            j = json.load(open(os.path.join(HERE, "weather", f"{d}_{y}.json")))
            h = j["hourly"]
            w[(d, y)] = {"time": [dt.datetime.fromisoformat(t) for t in h["time"]], "temp": h["temperature_2m"],
                         "rh": h["relative_humidity_2m"], "rain": h["precipitation"],
                         "grid": (j["latitude"], j["longitude"], j["elevation"])}
    return w


def weather_at(W, district, season, scan_day, rules):
    w = W[(district, season)]
    end = dt.datetime.combine(scan_day, dt.time(10))
    lo = bisect.bisect_left(w["time"], end - dt.timedelta(hours=72))
    idx = range(lo, bisect.bisect_left(w["time"], end))
    risk, run, max_t = assess_weather([w["temp"][i] for i in idx], [w["rh"][i] for i in idx],
                                      [w["rain"][i] for i in idx], rules.weather)
    days = []
    for k in range(5):
        day = scan_day + dt.timedelta(days=k)
        a = bisect.bisect_left(w["time"], dt.datetime.combine(day, dt.time(0)))
        ii = [i for i in range(a, min(a + 24, len(w["time"]))) if w["time"][i].date() == day]
        if not ii:
            break
        temps = [w["temp"][i] for i in ii if w["temp"][i] is not None]
        days.append({"day": "today" if k == 0 else "tomorrow" if k == 1 else day.strftime("%a"),
                     "date": day.isoformat(), "rain_mm": round(sum(w["rain"][i] or 0 for i in ii), 1),
                     "min_c": round(min(temps)), "max_c": round(max(temps))})
    return {"risk": risk, "longest_run_hours": run, "max_temp_c": None if max_t is None else round(max_t, 1),
            "next_days": days, "grid": w["grid"]}


def draw_situation(rng, rules, W):
    while True:
        district = rng.choice(list(DISTRICTS))
        season = rng.choice([2024, 2025])
        late = rng.random() < 0.2
        if late:
            sown = dt.date(season - 1, 12, 11) + dt.timedelta(rng.randint(0, 25))
        else:
            sown = dt.date(season - 1, 11, 1) + dt.timedelta(rng.randint(0, 39))
        stage = rng.choices(list(STAGE_WEIGHTS), weights=list(STAGE_WEIGHTS.values()))[0]
        win = stage_window(sown, stage)
        if not win:
            continue
        scan = sown + dt.timedelta(rng.randint(*win))
        if scan > dt.date(season, 4, 29) or scan < dt.date(season - 1, 11, 4):
            continue
        assert estimate_stage(sown, scan) == stage
        variety = rng.choice(VARIETIES)
        spray = None
        if rng.random() < 0.5:
            days = rng.randint(2, 40)
            if days < (scan - sown).days - 20:
                spray = {"product": rng.choice(SPRAY_PRODUCTS), "days_ago": days}
        q = rng.randrange(len(QUESTIONS))
        return {"district": district, "season": season, "sown_on": sown, "late_sown": late, "scan_date": scan,
                "stage": stage, "variety": variety, "last_spray": spray, "acres": rng.choice([2, 5, 12]),
                "question": q, "weather": weather_at(W, district, season, scan, rules)}


def rule_ctx(rules, sev, s):
    p = rules.product(s["last_spray"]["product"]) if s["last_spray"] else None
    return {"severity": sev, "stage": s["stage"], "variety": rules.resistance_for(s["variety"]),
            "weather": s["weather"]["risk"], "days_since_spray": s["last_spray"]["days_ago"] if s["last_spray"] else None,
            "last_spray_frac": p["frac"] if p else []}


def select(photos, per_photo, rng, rules, W):
    pools = {}
    for ph in photos:
        pool = []
        for _ in range(POOL):
            s = draw_situation(rng, rules, W)
            s["rule"] = rules.advise(rule_ctx(rules, ph["measured_pct"], s))["rule"]
            pool.append(s)
        pools[ph["photo_id"]] = pool
    counts = {k: Counter() for k in ("rule", "stage", "variety", "district", "weather", "q")}
    chosen = []
    order = [ph for ph in photos for _ in range(per_photo)]
    rng.shuffle(order)
    for ph in order:
        pool = pools[ph["photo_id"]]

        def cost(s):
            return (counts["rule"][s["rule"]], counts["stage"][s["stage"]] + counts["variety"][s["variety"]]
                    + counts["district"][s["district"]] + counts["weather"][s["weather"]["risk"]] + counts["q"][s["question"]],
                    rng.random())
        s = min(pool, key=cost)
        pool.remove(s)
        for k, v in [("rule", s["rule"]), ("stage", s["stage"]), ("variety", s["variety"]),
                     ("district", s["district"]), ("weather", s["weather"]["risk"]), ("q", s["question"])]:
            counts[k][v] += 1
        chosen.append((ph, s))
    return chosen


def findings(ph, s, rules, ctx):
    """The intermediate findings document: observations only, each with its
    provenance. The rules' decision is NOT in here; it is what the
    get_spray_advice tool returns (and what some variants never see)."""
    v = rules.varieties.get(s["variety"])
    sp = s["last_spray"]
    prod = rules.product(sp["product"]) if sp else None
    w = s["weather"]
    das = (s["scan_date"] - s["sown_on"]).days
    return {
        "scan": {
            "finding": "stripe (yellow) rust" if ph["measured_pct"] > 0 else "no stripe rust found",
            "rust_percent_of_leaf": ph["measured_pct"],
            "severity": cobb_level(ph["measured_pct"]),
            "rust_patches": f"{ph['rust_patches']} of {ph['patches']}",
            "provenance": "app scan pipeline: ViT-Tiny int8 patch classifier (224 px, 32 px overlap, p>=0.5) on the photo "
                          "shrunk to 2000 px; % = rust patches / all patches. Triage step assumed to route to stripe rust "
                          "(the bundled triage model is an untrained placeholder).",
        },
        "field": {
            "district": DISTRICTS[s["district"]]["name"] + ", Punjab, Pakistan",
            "zone": DISTRICTS[s["district"]]["zone"],
            "scan_date": s["scan_date"].isoformat(),
            "sown_on": s["sown_on"].isoformat(),
            "days_since_sowing": das,
            "crop_stage_estimate": s["stage"].replace("_", " "),
            "variety": v["en"] if v else "not known",
            "variety_yellow_rust_rating": (v["resistance"] + " (" + v["basis"] + ")") if v else "not known",
            "acres": s["acres"],
            "provenance": "farmer's My field entry (sowing date, variety, acres); stage estimated from days since sowing "
                          "(my_field.dart, calendar values for Punjab, not yet agronomist-checked)",
        },
        "diary": {
            "last_spray": "none logged" if not sp else
            f"{(prod['brands'] or [prod['active']])[0]} ({prod['active']}, FRAC {'+'.join(prod['frac'])}) {sp['days_ago']} days ago",
            "provenance": "farmer's diary in the app",
        },
        "weather": {
            "last_3_days_rust_risk": {"favourable": "favours rust", "unfavourable": "does not favour rust",
                                      "unknown": "not known"}[w["risk"]],
            "longest_infection_run_hours": w["longest_run_hours"],
            "max_temp_last_3_days_c": w["max_temp_c"],
            "next_days": w["next_days"],
            "provenance": f"Open-Meteo historical archive (ERA5-based), grid point {w['grid'][0]:.2f}N {w['grid'][1]:.2f}E, "
                          f"{w['grid'][2]:.0f} m; infection event = RH > {rules.weather['rh_min']}%, "
                          f"{rules.weather['temp_min']}-{rules.weather['temp_max']} C, rain <= {rules.weather['rain_max_mm']} mm/h "
                          f"for >= {rules.weather['min_hours']} h in a row (El Jarroudi et al. 2017; rv4_0007)",
        },
    }


def main():
    rules = Rules()
    W = load_weather()
    photos = json.load(open(os.path.join(HERE, "photos.json")))["photos"]
    rng = random.Random(SEED)
    cases = []
    for split, per in [("dev", 1), ("test", 2)]:
        chosen = select([p for p in photos if p["split"] == split], per, rng, rules, W)
        for i, (ph, s) in enumerate(chosen, 1):
            ctx = rule_ctx(rules, ph["measured_pct"], s)
            out = rules.advise(ctx)
            oracle = rules.advise(rule_ctx(rules, ph["oracle_pct_of_leaf"], s))
            q_en, q_ur = QUESTIONS[s["question"]]
            cases.append({
                "case_id": f"{split[0].upper()}{i:03d}", "split": split, "photo_id": ph["photo_id"],
                "photo": f"photos/{split}/{ph['photo_id']}.jpg", "overlay": f"photos/{split}/{ph['photo_id']}_overlay.jpg",
                "question_en": q_en, "question_ur": q_ur,
                "findings": findings(ph, s, rules, ctx),
                "rules_input": ctx, "rules_output": out,
                "oracle": {"rust_percent_of_leaf": ph["oracle_pct_of_leaf"], "rule": oracle["rule"],
                           "decision": oracle["decision"]},
                "factors": {"district": s["district"], "season": s["season"], "late_sown": s["late_sown"],
                            "stage": s["stage"], "variety": s["variety"], "weather": s["weather"]["risk"],
                            "last_spray": s["last_spray"], "question": s["question"]},
                "provenance": {"rules_sha256_12": rules.sha, "rules_reviewed": rules.reviewed},
            })
    with open(os.path.join(HERE, "cases.jsonl"), "w", encoding="utf-8") as f:
        for c in cases:
            f.write(json.dumps(c, ensure_ascii=False, default=str) + "\n")

    # Parity fixture: every case's rules input and the Python engine's answer.
    json.dump([{"case_id": c["case_id"], "input": c["rules_input"], "rule": c["rules_output"]["rule"],
                "products": c["rules_output"]["products"], "notes": c["rules_output"]["notes"]} for c in cases]
              + [{"case_id": f"stage_{d}", "sown_on": sown, "day": day, "stage": estimate_stage(dt.date.fromisoformat(sown), dt.date.fromisoformat(day))}
                 for d, (sown, day) in enumerate([("2024-11-15", "2025-01-10"), ("2024-11-15", "2025-02-20"),
                                                  ("2024-12-20", "2025-03-10"), ("2025-01-02", "2025-04-20"),
                                                  ("2024-11-01", "2025-03-30"), ("2024-12-11", "2025-03-25")])],
              open(os.path.join(HERE, "rule_parity.json"), "w"), indent=1)

    # Summary.
    md = ["# Case set", "", "Generated by `build_cases.py` from `photos.json`. One line per case in `cases.jsonl`.", ""]
    for split in ("dev", "test"):
        cs = [c for c in cases if c["split"] == split]
        md += [f"## {split}: {len(cs)} cases, {len({c['photo_id'] for c in cs})} photos", ""]
        for key, get in [("rule (measured severity)", lambda c: c["rules_output"]["rule"]),
                         ("decision (measured)", lambda c: c["rules_output"]["decision"]),
                         ("decision (oracle severity)", lambda c: c["oracle"]["decision"]),
                         ("stage", lambda c: c["factors"]["stage"]), ("variety", lambda c: c["factors"]["variety"]),
                         ("district", lambda c: c["factors"]["district"]), ("weather", lambda c: c["factors"]["weather"]),
                         ("last spray", lambda c: "none" if not c["factors"]["last_spray"] else c["factors"]["last_spray"]["product"])]:
            cnt = Counter(get(c) for c in cs)
            md.append(f"- **{key}**: " + ", ".join(f"{k} {v}" for k, v in cnt.most_common()))
        agree = sum(c["rules_output"]["decision"] == c["oracle"]["decision"] for c in cs)
        md += [f"- measured and oracle severity give the same decision in {agree} of {len(cs)} cases", ""]
    open(os.path.join(HERE, "CASES.md"), "w").write("\n".join(md))
    print("\n".join(md))


if __name__ == "__main__":
    main()
