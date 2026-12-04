# RAG Dataset v4 — Wheat Stripe/Yellow Rust (curated)

Built from `Dataset/rag_staging/rag_v4_candidates_STAGING.xlsx` (131 candidates) by
`build_rag_v4.py`.

**Only rows whose source I fetched and read myself are written to the corpus files.**
Everything else is quarantined in `pending_verification.csv` and is not ingestable.

**Current state (4 Dec 2026).** The figures below this section describe the first build
(August 2026) and are kept for the record.

| | Rows |
|---|---|
| **Prose rows** (14 files, ids `rv4_NNNN`, source read first-hand) | **135** |
| **Lookup-table rows** (3 files, `build_tables.py`) | **67** |
| Quarantined in `pending_verification.csv` | 0 |
| Rejected at review, with reasons in `decisions.csv` | 46 |

The mobile app bundles all 17 files unchanged in `mobile-app/assets/rag/v4/` and loads every
row (`mobile-app/test/rag_corpus_test.dart` checks this). The Q&A evaluation set is in `eval/`:
149 pairs covering all 202 rows, none yet signed off by an expert.

**Corrections, 4 Dec 2026** (all against the CIB&RC list and PAU Package of Practices in
`_txt/`; each corrected row says so in its `confidence` column):

- Propiconazole 25% EC *is* registered in India for wheat stripe (yellow) rust, at the same rate
  as for leaf rust, stem rust and Karnal bunt. `rv4_0096` and `tx_036` had said Karnal bunt only.
- The 25 l/ha drone entry (47-day PHI) belongs to pyraclostrobin + epoxiconazole SE, not
  pymetrozine + thiamethoxam + hexaconazole (`rv4_0097`, `tx_035`).
- The 55-day PHI entry belongs to fluxapyroxad + pyraclostrobin SC, not fluopyram +
  tebuconazole (`rv4_0095`, `tx_032`).
- Two missed registrations added: azoxystrobin + cyproconazole SC (`tx_037`, with a 20 l/ha
  drone volume) and picoxystrobin + propiconazole SC (`tx_038`).
- PBW 872 in the PAU variety table was blank; filled from the PAU text (`varin_001`).
- Kresoxim-methyl SC dose unit corrected from g to ml (`tx_033`).

The first three were the PDF table read one product too early. Every other CIB&RC row and
every PAU variety row was re-checked against the source and matches.

*First build (August 2026):*

| | Rows |
|---|---|
| **Ingestable** (source read first-hand, content quoted from it) | **76** |
| Quarantined in `pending_verification.csv` (source not yet read) | 18 |
| Rejected at review, with reasons in `decisions.csv` | 41 |

The split is deliberate: a row is either backed by text I actually read, or it is not in
the corpus. There is no middle tier.

Regenerate with:

```bash
python3 build_rag_v4.py
```

## Was the staging list appropriate to use as-is?

**No — and it never claimed to be.** The staging sheet is a review queue, not a corpus.
Its own Instructions tab flags this explicitly: 99 of 131 rows were marked `Needs Edit`,
6 `Rejected`, and only 26 left at `Pending`. Not one row was marked `Approved`. Ingesting
it unchanged would have been ingesting the sheet's own list of known defects.

Three structural problems made a straight import impossible:

1. **The `content` column is not corpus text for a large part of the sheet.** All 25
   legacy variety rows read as audit notes — *"Claimed genes in v1/v2: Lr1, Lr10, Yr5,
   Sr2"* followed by a `reviewer_notes` field explaining that those genes are wrong.
   Embedding that verbatim would put the false claim in the retrievable text and the
   correction in a column the retriever never sees. Every kept variety row was rewritten
   so the *verified* fact is the content.

2. **Roughly a third of the rows attach real citations to numbers the source does not
   contain.** The staging sheet caught these itself: a China-specific cultivar trial
   presented as a global estimate, PstS1's dispersal history labelled PstS2, a WSU
   forecast's 0–40% range quoted as 40–60%, North American and Chinese loss figures
   understated by 5–10×, a CIMMYT article credited with a stripe-rust-only figure it
   never gives. A citation that does not support its claim is worse than no citation —
   it makes the error look checked.

3. **The v1/v2 numeric fields are fabricated by design.** `rag_v2`'s own README admits
   yield, cost and efficacy figures are "illustrative, rounded". In a retrieval corpus
   they stop being illustrative: an LLM asked "how much does spraying cost" will read
   `$75-95/ha` and answer with it. All of them are stripped.

So: the sheet is the *right* raw material — it is genuinely well-researched and its
self-flagging is honest and unusually thorough — but it needed the row-by-row pass to
become a database.

## What was applied

| Rule | Effect |
|---|---|
| No unsourced numbers | Every `$/ha`, efficacy `%` and invented yield figure removed |
| Correct or cut | Rows whose verification found a mismatch are rewritten to what the source says, or dropped if the true value is unknown |
| Genes must be verified | Variety rows assert only confirmed resistance genes; 12 of 25 legacy variety rows dropped outright |
| Susceptibility is information | Varieties documented as susceptible (Faisalabad-2008, HD 2967, Inqilab-91, PBW 343, Sonalika) are kept **as susceptible** — the inverse of what v1/v2 claimed, and more useful |
| Rates only where sourced | Fungicide rows keep active ingredient, FRAC group, timing and mode; application rates appear only in the cited Pakistan trial and Punjab (India) advisory |
| Stripe rust is the scope | Leaf and stem rust appear only for differential diagnosis, never as treatment advice; all Ug99 and stem-rust fungicide rows dropped |
| Region is explicit | Every row carries `region_scope`, so a US Pacific Northwest threshold is not silently served as Pakistani advice |

## Files

| File | Rows | Covers |
|---|---|---|
| `disease_biology.csv` | 8 | Pathogen identity, life cycle, dispersal, temperature and dew requirements, infection-event thresholds |
| `symptoms_diagnosis.csv` | 6 | Visual symptoms, field identification procedure, differential diagnosis vs leaf and stem rust |
| `epidemiology_races.csv` | 5 | PstS1/PstS2/Warrior lineages, spread histories, global susceptibility shift, why ratings expire |
| `resistant_varieties_genes.csv` | 9 | All-stage vs adult-plant resistance, HTAP, pleiotropic APR clusters, CIMMYT lines, pyramiding |
| `varieties_regional.csv` | 18 | Named varieties for Pakistan, India, Ethiopia, Kenya, CIMMYT germplasm and corrected North American entries |
| `fungicide_treatment.csv` | 23 | FRAC groups, rotation, protective vs curative, timing, spray thresholds, sourced regional rates, active ingredients |
| `biological_cultural_control.csv` | 11 | Endophytic biocontrol, nitrogen tradeoff, green bridge, planting date, IPM framing |
| `monitoring_forecasting.csv` | 5 | Forecasting methodology and accuracy, early warning systems, scouting |
| `economics_decisions.csv` | 8 | Spray thresholds, yield-benefit variability, loss statistics at global, regional and field scale |

Schema: `id, candidate_id, topic, content, source_name, source_url, confidence, region_scope`.

`candidate_id` points back to the staging sheet row, so any entry can be traced to its
review record. `confidence` states plainly what was corrected or stripped and, where a
source was inaccessible, says so.

## Known limits

- *(Resolved: `pending_verification.csv` is now empty.)* **18 rows sat in `pending_verification.csv`** and were NOT ingestable. They are not known
  to be wrong — they are simply not backed by text I read myself. Two groups:
  (a) sources that block automated fetching (ResearchGate, academia.edu, MDPI,
  ScienceDirect, Springer, Nature, IOPscience and some PMC pages return 403, CAPTCHA or a
  bot-detection wall), and (b) rows that never had a citation at all — the IPM, scouting,
  cultural-practice, gene-pyramiding and biocontrol framing statements. **See
  `NEEDS_SOURCING.md`** for the row-by-row list, the blocker on each, and what to try.
  Group (b) has since been cleared: every framing row was re-pointed at a source already
  verified in this corpus, where that source genuinely supports the statement.
- **The named-variety rows are the biggest remaining gap.** Attila, Pavon 76, Borlaug100,
  Jagger, Duster, Glenn, TAM 112, Strongfield, HD 2967, DBW 187, Sonalika, BARS-09,
  Faisalabad-2008 and the landrace PI 388060 all cite blocked pages. Getting these needs a
  route to the real text — publisher PDFs, institutional repositories, or national variety
  registers — not another automated fetch.
- **Where PDFs were reachable, they worked.** Two of the most valuable sources in the
  corpus (Kansas State EP130 and Pakistan Journal of Botany 46(2)) were recovered by
  pulling the PDF and extracting its text locally. The same trick is worth trying on the
  remaining blocked variety citations.

- **Regional coverage is uneven.** Pakistan and India are reasonably served; Kenya rests
  on one peer-reviewed variety (Kasuku) after the blog-sourced rows were cut; China has
  no variety-level content left after the Xinjiang/Sichuan citation mismatch.
- **`varieties_regional` skews toward what is documented, not what is currently sold.**
  Several entries record that a variety is now susceptible — accurate, but it means the
  corpus is better at "is this variety still safe" than "what should I plant this year".
- **One row is season-dated** (`monitoring_forecasting_02`, the 2026 WSU forecast). It is
  included as an illustration of forecast output and labelled as such; it should be
  refreshed or dropped rather than served as current advice.
- *(Resolved.)* The mobile app now bundles and loads this corpus. The desktop
  `database/load_wheat_rust_data.py` still points at the original `Dataset/wheat_varieties.csv`;
  the desktop app is legacy and will not be updated.
- **Scope is wheat stripe rust.** The app's photo triage now names 29 conditions across five
  crops (brown rust, cotton leaf curl, maize rust and others). Their advice cards come from
  `triage-model/exports/advice.json`, not from this corpus, and all 31 are still empty.

## Relationship to earlier versions

`rag_v4` supersedes `rag_v2` and `rag_v3_cited` in content: every row of both was passed
through the staging review and is represented here as either a kept (usually corrected)
entry or a recorded rejection. The older folders are left untouched for diffing. The
26-row v1/v2 numeric-field style — illustrative costs and efficacy percentages — is not
carried forward in any form.
