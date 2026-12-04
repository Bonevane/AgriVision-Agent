"""The rag_v4 knowledge base exactly as the app indexes it
(mobile-app/lib/rag/rag_corpus_loader.dart): same ids, same embedded text,
same transfers_to_pakistan tag, same Pakistan filter."""
import csv
import os
from dataclasses import dataclass, field

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CORPUS = os.path.join(ROOT, "mobile-app", "assets", "rag", "v4")

PROSE = ["biological_cultural_control", "disease_biology", "economics_decisions", "epidemiology_races",
         "fungicide_treatment", "general_agronomy", "monitoring_forecasting", "pakistan_agronomy",
         "resistant_varieties_genes", "severity_assessment", "spray_operations", "symptoms_diagnosis",
         "varieties_regional", "variety_agronomy"]
TABLES = {"treatment_application": ("tx", ["active_ingredient", "product_example"], "region_validity"),
          "variety_agronomy_table": ("varin", ["variety_name"], "region"),
          "pakistan_variety_table": ("varpk", ["variety_name"], "zone")}


@dataclass
class Doc:
    id: str
    text: str            # what the app embeds
    topic: str
    category: str
    source: str
    transfer: str        # YES / YES_WITH_CAVEATS / INDICATIVE_ONLY / NO
    region: str
    schema: str
    meta: dict = field(default_factory=dict)


def infer_transfer(region):
    r = region.lower()
    if "pakistan" in r:
        return "YES"
    if "united states" in r or "spain" in r or "gujarat" in r:
        return "INDICATIVE_ONLY"
    if "india" in r or "punjab" in r:
        return "INDICATIVE_ONLY"
    return "YES_WITH_CAVEATS"


def _rows(name):
    with open(os.path.join(CORPUS, name + ".csv"), encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def load_corpus():
    docs = []
    for name in PROSE:
        for r in _rows(name):
            if not r.get("id"):
                continue
            docs.append(Doc(r["id"], f"{r.get('topic', '')}\n{r.get('content', '')}".strip(), r.get("topic", ""),
                            r.get("category") or name, r.get("source_name", ""), r.get("transfers_to_pakistan", ""),
                            r.get("region_scope", ""), "prose", r))
    for name, (prefix, title_cols, region_col) in TABLES.items():
        for i, r in enumerate(_rows(name), 1):
            lines = [f"{k}: {v}" for k, v in r.items() if v and v.strip() and k not in ("source", "confidence")]
            if not lines:
                continue
            region = r.get(region_col, "")
            docs.append(Doc(f"{prefix}_{i:03d}", "\n".join(lines),
                            " - ".join(r[c] for c in title_cols if r.get(c, "").strip()), name, r.get("source", ""),
                            r.get("transfers_to_pakistan") or infer_transfer(region), region, "table", r))
    return docs


def pakistan_ok(doc):
    """The app's default filter: drop rows tagged NO."""
    return doc.transfer != "NO"
