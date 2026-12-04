"""Builds the expert review workbook for the knowledge base and the Q&A set.

    rag-agent/.venv/bin/python rag-agent/Dataset/rag_v4/review/build_review_pack.py [--web DIR]

--web DIR: text copies of the cited web pages (DIR/index.json maps each URL to
a .txt file in DIR), used to check quotes whose source is not in _txt/. The
copies are not kept in the repo.

Writes review/AgriVision_knowledge_review.xlsx from the corpus CSVs and
eval/qa_pairs.csv, so rerun it after any rebuild. The reviewer fills in the
Verdict and Comment columns and their name on "Start here"; import_review.py
reads the returned file back (sign-offs go to eval/signoff.csv, which
qa_source.py merges into qa_pairs.csv).

Needs openpyxl (pip install openpyxl==3.1.5).
"""
import csv
import glob
import json
import os
import re
import sys
from datetime import date

from openpyxl import Workbook
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.worksheet.datavalidation import DataValidation

HERE = os.path.dirname(os.path.abspath(__file__))
CORPUS = os.path.dirname(HERE)
OUT = os.path.join(HERE, "AgriVision_knowledge_review.xlsx")

VERDICTS = ["Correct", "Needs a change", "Wrong", "Not sure"]
PROSE = ["disease_biology", "symptoms_diagnosis", "epidemiology_races", "resistant_varieties_genes",
         "varieties_regional", "fungicide_treatment", "spray_operations", "biological_cultural_control",
         "severity_assessment", "monitoring_forecasting", "economics_decisions", "general_agronomy",
         "pakistan_agronomy", "variety_agronomy"]
TABLES = [("treatment_application", "tx"), ("variety_agronomy_table", "varin"), ("pakistan_variety_table", "varpk")]
CATEGORY = {
    "factual_single": "Fact from one row",
    "factual_multi": "Fact from several rows",
    "region_sensitive": "Answer depends on the country",
    "out_of_scope": "App should say it does not know",
    "counter_parametric": "Corrects a common belief",
    "numeric_precision": "Exact number",
}
TRANSFER = {
    "YES": "Yes",
    "YES_WITH_CAVEATS": "Yes, with caveats",
    "INDICATIVE_ONLY": "Indicative only (from another country)",
    "NO": "No: hidden from Pakistani farmers",
}

HEAD_FILL = PatternFill("solid", fgColor="1F5C3A")
HEAD_FONT = Font(bold=True, color="FFFFFF")
INPUT_FILL = PatternFill("solid", fgColor="FFF6D6")
WRAP = Alignment(wrap_text=True, vertical="top")


def read(name):
    return list(csv.DictReader(open(os.path.join(CORPUS, name + ".csv"), encoding="utf-8")))


def norm(s):
    s = s.lower().replace("\u2019", "'").replace("\u2018", "'").replace("\u201c", '"').replace("\u201d", '"')
    s = re.sub(r"[\u2010-\u2015]", "-", s)
    s = re.sub(r"(\w)-\s+(\w)", r"\1\2", s)
    return re.sub(r"\s+", " ", s).strip()


LOCAL = {os.path.basename(f): norm(open(f, encoding="utf-8", errors="ignore").read())
         for f in glob.glob(os.path.join(CORPUS, "_txt", "*.txt"))}


def squash(s):
    """Letters and digits only: PDF text has stray spaces inside words."""
    return re.sub(r"[^a-z0-9]", "", s)


LOCAL = {k: squash(v) for k, v in LOCAL.items()}


WEB = {}
WEB_DATE = ""
if "--web" in sys.argv:
    _dir = sys.argv[sys.argv.index("--web") + 1]
    for _url, _file in json.load(open(os.path.join(_dir, "index.json"))).items():
        WEB[_url] = squash(norm(open(os.path.join(_dir, _file), encoding="utf-8", errors="ignore").read()))
    WEB_DATE = date.fromtimestamp(os.path.getmtime(os.path.join(_dir, "index.json"))).strftime("%-d %b %Y")


def quote_matched(quote, urls=()):
    """Whether every part of the quote is found word for word (spacing and
    punctuation aside) in a copy of its source: the saved texts in _txt/,
    then (with --web) the cited pages."""
    parts = [squash(norm(x)) for x in re.split(r"\.\.\.|\u2026", quote)]
    parts = [p for p in parts if len(p) >= 5]
    if not parts:
        return ""

    def found(texts):
        return [any(p in t for t in texts) for p in parts]

    local = found(list(LOCAL.values()))
    if all(local):
        return "Yes"
    pages = [WEB[u] for u in urls if u in WEB]
    if pages:
        both = [a or b for a, b in zip(local, found(pages))]
        if all(both):
            return f"Yes (web page, {WEB_DATE})"
        return "Partly: check by hand" if any(both) else "Not found: check by hand"
    return "Partly: check by hand" if any(local) else "Not checked (page blocks downloads)"


def sheet(wb, title, columns, rows, input_cols=("Verdict", "Comment or correction")):
    ws = wb.create_sheet(title)
    names = [c for c, _ in columns] + list(input_cols)
    ws.append(names)
    for r in rows:
        ws.append(list(r) + [""] * len(input_cols))
    for i, (_, width) in enumerate(columns, 1):
        ws.column_dimensions[ws.cell(1, i).column_letter].width = width
    for j, name in enumerate(input_cols, len(columns) + 1):
        ws.column_dimensions[ws.cell(1, j).column_letter].width = 16 if name == "Verdict" else 40
    for cell in ws[1]:
        cell.fill, cell.font, cell.alignment = HEAD_FILL, HEAD_FONT, WRAP
    for row in ws.iter_rows(min_row=2):
        for cell in row:
            cell.alignment = WRAP
        for cell in row[len(columns):]:
            cell.fill = INPUT_FILL
    if "Verdict" in input_cols and rows:
        col = ws.cell(1, len(columns) + 1).column_letter
        dv = DataValidation(type="list", formula1='"' + ",".join(VERDICTS) + '"', allow_blank=True)
        dv.add(f"{col}2:{col}{len(rows) + 1}")
        ws.add_data_validation(dv)
    ws.freeze_panes = "B2"
    ws.auto_filter.ref = ws.dimensions
    return ws


def main():
    prose = {}
    for f in PROSE:
        for r in read(f):
            r["_file"] = f
            prose[r["id"]] = r
    tables = {}
    for f, prefix in TABLES:
        for i, r in enumerate(read(f), 1):
            tables[f"{prefix}_{i:03d}"] = r
    pairs = list(csv.DictReader(open(os.path.join(CORPUS, "eval", "qa_pairs.csv"), encoding="utf-8")))

    wb = Workbook()
    start = wb.active
    start.title = "Start here"
    n_check = len(CHECK_FIRST)
    lines = [
        ("AgriVision knowledge base and Q&A review", None),
        ("", None),
        ("What this is", "The wheat stripe (yellow) rust knowledge the AgriVision app's advisor answers from, and the "
         "question-and-answer set we use to test those answers. Everything is in English; the app answers farmers "
         "in Urdu, and the Urdu wording is checked separately."),
        ("What we need", "Is each fact correct, and is it right for a farmer in Pakistani Punjab? Please start with "
         f"the {n_check} items on 'Check first': those are the places we are least sure about."),
        ("How", "Pick a Verdict in the yellow column of each row you review (Correct / Needs a change / Wrong / "
         "Not sure) and write the correction or reason in the Comment column. Rows left blank count as not "
         "reviewed. Only Q&A pairs marked Correct are counted as signed off."),
        ("Your name", ""),
        ("Date reviewed", ""),
        ("", None),
        ("Sheets", "Check first: the open questions. Q&A pairs: 149 questions with their reference answers. "
         "Knowledge base: 135 written facts. Dose table: 38 product and dose rows. Variety tables: 29 rows."),
        ("Sources", "Every fact names its source and links to it. 'Quote matched' on the Q&A sheet says whether "
         "the quoted words were found, word for word, in a copy of the source (our saved PDFs, or the web page "
         "as downloaded on the date shown). 'Check by hand' means the words were not found as written: often a "
         "light rewording or a quote pieced together from a table, sometimes a page that changed since. "
         "'Not checked' means the site refused automated downloads."),
        ("Built", f"{date.today().isoformat()} from rag-agent/Dataset/rag_v4 (commit the file was built from is in "
         "git history)."),
    ]
    for label, text in lines:
        start.append([label, text])
    start.column_dimensions["A"].width = 18
    start.column_dimensions["B"].width = 110
    start["A1"].font = Font(bold=True, size=14)
    for row in start.iter_rows(min_row=2):
        row[0].font = Font(bold=True)
        for c in row:
            c.alignment = WRAP
    for ref in ("B6", "B7"):
        start[ref].fill = INPUT_FILL

    sheet(wb, "Check first", [("#", 5), ("What to check", 38), ("Where", 22), ("What we have now", 60),
                              ("Why we are unsure", 50)],
          [(i, *c) for i, c in enumerate(CHECK_FIRST, 1)])

    def row_sources(ids):
        out = []
        for c in ids:
            r = prose.get(c)
            if r and r.get("source_url"):
                out.append(r["source_url"])
            elif c in tables:
                src = tables[c].get("source", "")
                m = re.search(r"https?://\S+", src)
                out.append(m.group(0) if m else src.split("|")[0].strip())
        return "\n".join(dict.fromkeys(out))

    qa_rows = []
    for p in pairs:
        refs = [c for c in p["reference_context_ids"].split(";") if c]
        alts = [c for c in p.get("alt_context_ids", "").split(";") if c]
        must = "\n".join(x for x in [
            p.get("expected_behaviour", ""),
            ("Common belief it corrects: " + p["parametric_claim"]) if p.get("parametric_claim") else "",
            "Rests on a lower-confidence source." if p.get("low_confidence_source") == "yes" else "",
        ] if x)
        urls = [prose[c]["source_url"] for c in refs if c in prose and prose[c].get("source_url")]
        qa_rows.append((p["qid"], CATEGORY.get(p["category"], p["category"]), p["region"], p["question"],
                        p["ground_truth"], must, p["source_quote"], quote_matched(p["source_quote"], urls),
                        p["source_ref"] + ("\n" + row_sources(refs) if refs else ""),
                        ";".join(refs + alts), p.get("reviewer_note", "")))
    sheet(wb, "Q&A pairs", [("Id", 7), ("Kind", 16), ("Region", 14), ("Question", 40), ("Reference answer", 60),
                            ("A good answer must also", 34), ("Quote from the source", 44), ("Quote matched", 12),
                            ("Source", 34), ("Knowledge rows", 16), ("Note from us", 30)], qa_rows)

    kb_rows = [(i, r["_file"].replace("_", " "), r["topic"], r["content"], r["source_name"], r["source_url"],
                r["confidence"], r["region_scope"], TRANSFER.get(r["transfers_to_pakistan"], r["transfers_to_pakistan"]))
               for i, r in sorted(prose.items())]
    sheet(wb, "Knowledge base", [("Id", 10), ("Group", 16), ("Topic", 30), ("Fact as the app reads it", 70),
                                 ("Source", 30), ("Link", 30), ("How sure we are, and what we changed", 44),
                                 ("Region", 16), ("Used for Pakistani farmers?", 18)], kb_rows)

    tx_cols = list(read("treatment_application")[0].keys())
    sheet(wb, "Dose table", [("Id", 8)] + [(c.replace("_", " "), 44 if c in ("source", "confidence") else 18)
                                          for c in tx_cols],
          [(i, *[r[c] for c in tx_cols]) for i, r in tables.items() if i.startswith("tx_")])

    var_rows = []
    for i, r in tables.items():
        if i.startswith("varin_"):
            var_rows.append((i, r["variety_name"], "Punjab, India (PAU)", r["release_year"], r["yellow_rust_resistance"],
                             r["brown_rust_resistance"], r["avg_yield_q_per_acre"], r["sowing_window"],
                             r["seed_rate"], r["notes"], r["source"]))
        elif i.startswith("varpk_"):
            var_rows.append((i, r["variety_name"], r["zone"], r["release_year"], r["yellow_rust"], r["brown_rust"],
                             "", "", r["seed_rate"], r["notes"], r["source"]))
    sheet(wb, "Variety tables", [("Id", 10), ("Variety", 18), ("Where", 18), ("Released", 10),
                                 ("Yellow rust", 26), ("Brown rust", 20), ("Yield (q/acre)", 10),
                                 ("Sowing window", 18), ("Seed rate", 18), ("Notes", 40), ("Source", 40)], var_rows)

    wb.save(OUT)
    print(f"{OUT}\n  {len(pairs)} Q&A pairs, {len(prose)} knowledge rows, {len(tables)} table rows, "
          f"{n_check} check-first items")


# The open questions, most important first. Keep these in plain words: they
# are read by the agronomist, not by us.
CHECK_FIRST = [
    ("The Pakistani dose for Nativo (trifloxystrobin + tebuconazole)",
     "rv4_0086, tx_011; the app's spray card",
     "The app tells Pakistani farmers 65 g per acre. That figure comes from a Pakistani agricultural website "
     "(Fasal Bachao), which says it reprints the doses as printed in earlier recommendations.",
     "Indian Punjab (PAU) gives 120 g per acre and the Indian registration 300 g per hectare (about 121 g per "
     "acre) for the same product. A Pakistani label or official recommendation would settle it."),
    ("The other Pakistani doses the app shows",
     "rv4_0086, tx_012 to tx_016",
     "Per acre: propiconazole (Tilt) 200 ml; azoxystrobin + difenoconazole (Amistar) 200 ml; triadimefon 100 g; "
     "flutriafol + tebuconazole (Topguard) 200 ml; difenoconazole 200 ml; sulphur 500 g.",
     "Same single, non-official source as above."),
    ("Is there a Pakistani rule for how long before harvest to stop spraying?",
     "rv4_0089; Q&A Q008, B024",
     "We tell farmers no Pakistani waiting period is established and to read the label. The Fasal Bachao page, "
     "as of 4 Dec 2026, now says the Wheat Research Institute booklet advises stopping all pesticide sprays on "
     "wheat 40 days before harvest.",
     "If that booklet rule is right, we should add it and change the two Q&A answers that say none exists."),
    ("Corrections we made to the Indian registration list (CIB&RC)",
     "rv4_0095, rv4_0096, rv4_0097; tx_032, tx_035, tx_036, tx_037, tx_038",
     "Propiconazole 25 EC is registered for yellow rust (we had said Karnal bunt only). The 25 l/ha drone entry "
     "is pyraclostrobin + epoxiconazole, and the 55-day entry is fluxapyroxad + pyraclostrobin (we had named the "
     "wrong products). Two missed registrations were added.",
     "Checked against the March 2024 list ourselves; a second pair of eyes on a regulatory table is worth it."),
    ("Rows hidden from Pakistani farmers",
     "rv4_0100 to rv4_0104, rv4_0111, rv4_0112, rv4_0119",
     "Nine rows tagged as not applying in Pakistan, so the app never shows them there: Indian Punjab sowing "
     "window, seed rate, variety lists, 'grow more than one variety', flag smut, very late sowing and the "
     "November checklist.",
     "Some read as general advice ('grow more than one variety', 'rogue and burn flag smut') that may well "
     "apply in Pakistan too."),
    ("Rows from less authoritative sources",
     "rv4_0039, rv4_0042, rv4_0086, rv4_0087, rv4_0088, rv4_0127, rv4_0131",
     "Seven rows rest on a commercial website, agricultural news, or a summary rather than a primary source. "
     "Each says why in its 'How sure we are' column.",
     "Keep, replace with a better source, or drop?"),
    ("The Pakistani field trial figures",
     "rv4_0059, tx_001 to tx_004",
     "Difenoconazole 22.2% / 21.1%, propiconazole 21.6% / 20.5%, sulphur 20.7% / 19.9%, metiram 20.1% / 19.4% "
     "(Layyah, 2018-19 and 2019-20).",
     "The paper calls these 'disease controlled' but they are recorded on the Cobb severity scale. We cannot "
     "tell whether they are severity left or reduction against the untreated plots."),
    ("Pakistani varieties",
     "varpk_001 to varpk_006, rv4_0120 to rv4_0127",
     "Six Pakistani varieties in detail (Akbar-2019, Dilkash-20, MH-21, BARS-09, Inqilab-91 as 'do not grow', "
     "Faisalabad-08 as the trial check), plus a list of recent AARI releases.",
     "Is anything widely grown or newly recommended for 2026-27 missing? Are the resistance ratings still "
     "current?"),
    ("Products in the PAU advisory that are not in the dose table",
     "rv4_0106 (PAU advisory)",
     "PAU also lists Taqat 300 g, Impact Xtra, Opera and Custodia for yellow rust. The dose table has no rows "
     "for them.",
     "Are any of these sold in Pakistan under the same names? If so we should add them with a Pakistani source."),
    ("Protective equipment and re-entry after spraying",
     "rv4_0099",
     "We say the knowledge base has no verified guidance and send farmers to the label.",
     "If you know a Pakistani source for basic spraying safety, we would add it."),
    ("A dated forecast example",
     "rv4_0129",
     "A worked example of a 2026 US (Washington State) stripe rust forecast, kept to show what a forecast looks "
     "like.",
     "Keep as an example, or drop as out of date?"),
]


if __name__ == "__main__":
    main()
