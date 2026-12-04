"""The agronomist's workbook: reference advisories for the case set (the
paper's analogue of ADRE's physician-written reports).

Two passes, in this order, so the app cannot anchor her judgement:
  1. Cases (blind): the leaf photo and the farm's facts, as a field officer
     would hear them. She writes her own decision and advice. The app's
     measurement overlay and its decision are not shown.
  2. Rules check: then, per case, the app's decision. Agree or not, and why.
     This is the audit of rust_rules.json.

One workbook per split: dev (30 cases) first, so we can check the
instructions work before she spends time on test (120).

Usage (from the repo root):
    rag-agent/.venv/bin/python -I paper/annotation/build_workbook.py --split dev
Writes paper/annotation/out/<split>/AgriVision_reference_advisories_<split>.xlsx
with the photos in photos/ beside it (send the whole folder).
"""
import argparse
import json
import os
import shutil

from openpyxl import Workbook
from openpyxl.drawing.image import Image as XLImage
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.worksheet.datavalidation import DataValidation
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
CASES = os.path.join(HERE, "..", "cases", "cases.jsonl")
HEAD_FILL = PatternFill("solid", fgColor="1F5C3A")
HEAD_FONT = Font(bold=True, color="FFFFFF")
INPUT_FILL = PatternFill("solid", fgColor="FFF6D6")
WRAP = Alignment(wrap_text=True, vertical="top")
THUMB = 300

SEVERITY = ["No rust", "Trace (under 1%)", "1-5%", "5-10%", "10-25%", "25-50%", "Over 50%", "Can't tell from photo"]
DECISIONS = ["Spray now", "Don't spray yet, check again", "No spray needed", "Not sure"]
PRODUCTS = ["Nativo (trifloxystrobin + tebuconazole)", "Amistar Top / Rekado (azoxystrobin + difenoconazole)",
            "Tilt (propiconazole)", "Difenoconazole", "Topguard (flutriafol + tebuconazole)",
            "Any of these is fine", "Other (write it in the note)"]
AGREE = ["Agree", "Agree, but the wording needs a change", "Disagree", "Not sure"]
DECISION_KEY = {"Spray now": "spray", "Don't spray yet, check again": "monitor", "No spray needed": "no_spray"}
APP_WORDS = {"spray": "Spray", "monitor": "Don't spray yet, check again", "no_spray": "No spray needed"}


def facts(c):
    f = c["findings"]
    fd, w = f["field"], f["weather"]
    rain = ", ".join(f"{d['day']} {d['rain_mm']} mm" for d in w["next_days"] if d["rain_mm"] > 0) or "none"
    return "\n".join([
        f"Where: {fd['district']} ({fd['zone']})",
        f"Date of photo: {fd['scan_date']}",
        f"Sown: {fd['sown_on']} ({fd['days_since_sowing']} days ago). App's stage estimate: {fd['crop_stage_estimate']}",
        f"Variety: {fd['variety']}" + ("" if fd["variety"] == "not known" else f" (app lists it as {fd['variety_yellow_rust_rating']})"),
        f"Field size: {fd['acres']} acres",
        f"Last spray: {f['diary']['last_spray']}",
        f"Last 3 days: {w['last_3_days_rust_risk']} (longest run of cool, very humid hours: {w['longest_infection_run_hours']}); "
        f"hottest {w['max_temp_last_3_days_c']} C",
        "Next 5 days: " + "; ".join(f"{d['day']} {d['min_c']}-{d['max_c']} C" for d in w["next_days"]) + f". Rain: {rain}",
    ])


def header(ws, cols):
    for j, (name, width) in enumerate(cols, 1):
        cell = ws.cell(1, j, name)
        cell.fill, cell.font, cell.alignment = HEAD_FILL, HEAD_FONT, WRAP
        ws.column_dimensions[cell.column_letter].width = width
    ws.row_dimensions[1].height = 45
    ws.freeze_panes = "C2"


def dropdown(ws, col_letter, n, options, lists_ws, list_col):
    for i, o in enumerate(options, 1):
        lists_ws.cell(i, list_col, o)
    letter = lists_ws.cell(1, list_col).column_letter
    dv = DataValidation(type="list", formula1=f"Lists!${letter}$1:${letter}${len(options)}", allow_blank=True)
    ws.add_data_validation(dv)
    dv.add(f"{col_letter}2:{col_letter}{n + 1}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--split", choices=["dev", "test"], default="dev")
    a = ap.parse_args()
    cases = [json.loads(line) for line in open(CASES, encoding="utf-8")]
    cases = [c for c in cases if c["split"] == a.split]
    out = os.path.join(HERE, "out", a.split)
    os.makedirs(os.path.join(out, "photos"), exist_ok=True)
    thumbs = os.path.join(out, ".thumbs")
    os.makedirs(thumbs, exist_ok=True)

    wb = Workbook()
    start = wb.active
    start.title = "Start here"
    lines = [
        ("AgriVision: reference advice for wheat stripe rust cases", ""),
        ("", ""),
        ("What this is", "We are writing a research paper on AgriVision, a phone app that looks at a wheat leaf photo and "
                         "tells a Punjab farmer what to do about stripe (yellow) rust. To test the app's advice we need an "
                         "expert's own advice for the same situations. You are that expert."),
        ("What you do", f"Sheet 'Cases' has {len(cases)} cases. Each is one real leaf photo (from a wheat rust dataset) and "
                        "the facts the app knows about the farm. For each, please give the advice you would give that "
                        "farmer, in the yellow columns. The photo's file name is in column B: open it from the photos "
                        "folder to zoom in."),
        ("Then", "Only after finishing 'Cases', go to 'Rules check'. It shows what the app decided for each case. Tell us "
                 "if you agree. Please do not look at it before; we need your own judgement first."),
        ("Your advice", "Write it as you would say it to the farmer: 2 to 4 short, plain sentences. Say the decision first. "
                        "If spraying, name the product and dose per acre you would use. Mention anything they must not "
                        "get wrong (timing, rain, re-checking, safety). English is needed; Urdu is welcome as well."),
        ("If the photo isn't enough", "Choose 'Not sure' or 'Can't tell from photo' and say what you would need to know. "
                                      "That is a useful answer, not a failure."),
        ("About the facts", "The stage is the app's estimate from the sowing date. The weather is real recorded weather for "
                            "that district and date. The farm details (variety, last spray, sowing date) were set by us to "
                            "cover many situations. If any combination looks unrealistic, say so in the note."),
        ("Time", f"About 3 to 4 minutes a case, so about {round(len(cases) * 3.5 / 60, 1)} hours. Save as you go; "
                 "any part done is useful."),
        ("Your name", ""),
        ("Your role and organisation", ""),
        ("Date", ""),
    ]
    for i, (k, v) in enumerate(lines, 1):
        start.cell(i, 1, k).font = Font(bold=True, size=14 if i == 1 else 11)
        start.cell(i, 2, v).alignment = WRAP
    for r in (10, 11, 12):
        start.cell(r, 2).fill = INPUT_FILL
    start.column_dimensions["A"].width = 26
    start.column_dimensions["B"].width = 110

    lists = wb.create_sheet("Lists")
    ws = wb.create_sheet("Cases")
    cols = [("Case", 7), ("Photo file", 16), ("Leaf photo", 44), ("Farm facts", 62), ("Farmer asks", 26),
            ("How much of the leaf has rust?", 16), ("Your decision", 18), ("If spraying: product", 24),
            ("Dose per acre (if spraying)", 13), ("Check the field again in (days)", 11),
            ("Your advice to the farmer (English, 2-4 sentences)", 50), ("Same advice in Urdu (optional)", 40),
            ("Warnings or anything else the farmer must know", 32), ("Note to us (what you'd need to know, doubts)", 30)]
    header(ws, cols)
    for i, c in enumerate(cases, 2):
        src = os.path.join(HERE, "..", "cases", c["photo"])
        shutil.copy(src, os.path.join(out, "photos", os.path.basename(src)))
        im = Image.open(src)
        im.thumbnail((THUMB, THUMB))
        tpath = os.path.join(thumbs, c["case_id"] + ".png")
        im.save(tpath)
        xl = XLImage(tpath)
        ws.add_image(xl, f"C{i}")
        ws.row_dimensions[i].height = max(im.size[1], 150) * 0.78
        ws.cell(i, 1, c["case_id"])
        link = ws.cell(i, 2, os.path.basename(src))
        link.hyperlink = "photos/" + os.path.basename(src)
        link.font = Font(color="0563C1", underline="single")
        ws.cell(i, 4, facts(c))
        ws.cell(i, 5, c["question_en"] + "\n\n" + c["question_ur"])
        for j in range(1, 15):
            ws.cell(i, j).alignment = WRAP
        for j in range(6, 15):
            ws.cell(i, j).fill = INPUT_FILL
    n = len(cases)
    dropdown(ws, "F", n, SEVERITY, lists, 1)
    dropdown(ws, "G", n, DECISIONS, lists, 2)
    dropdown(ws, "H", n, PRODUCTS, lists, 3)

    rc = wb.create_sheet("Rules check")
    rcols = [("Case", 7), ("Photo file", 16), ("App measured", 14), ("App's decision", 18), ("App's reason", 48),
             ("App's medicine and dose", 30), ("App's extra notes", 40), ("Do you agree?", 16),
             ("If not: what is wrong, and what should the rule be?", 50)]
    header(rc, rcols)
    for i, c in enumerate(cases, 2):
        o = c["rules_output"]
        med = ""
        if o["products"]:
            p = next(p for p in json.load(open(os.path.join(HERE, "..", "..", "mobile-app", "assets", "rules", "rust_rules.json")))["products"]
                     if p["id"] == o["products"][0])
            med = f"{(p['brands'] or [p['active']])[0]} ({p['active']}), {p['dose']}"
        vals = [c["case_id"], os.path.basename(c["photo"]), f"rust on {c['findings']['scan']['rust_percent_of_leaf']}% of the leaf",
                APP_WORDS[o["decision"]] + (f"; check again in {o['rescout_days']} days" if o["rescout_days"] else ""),
                o["reason"], med, "\n".join(o["notes_en"])]
        for j, v in enumerate(vals, 1):
            rc.cell(i, j, v).alignment = WRAP
        rc.cell(i, 2).hyperlink = "photos/" + os.path.basename(c["photo"])
        for j in (8, 9):
            rc.cell(i, j).fill = INPUT_FILL
            rc.cell(i, j).alignment = WRAP
        rc.row_dimensions[i].height = 90
    dropdown(rc, "H", n, AGREE, lists, 4)
    lists.sheet_state = "hidden"
    wb.move_sheet("Cases", offset=-1)
    path = os.path.join(out, f"AgriVision_reference_advisories_{a.split}.xlsx")
    wb.save(path)
    shutil.rmtree(thumbs)
    print(path, n, "cases")


if __name__ == "__main__":
    main()
