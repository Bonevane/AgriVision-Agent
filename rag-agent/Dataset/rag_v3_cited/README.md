# RAG Dataset v3 (cited) — Wheat Stripe/Yellow Rust

First installment of a properly-sourced expansion of the RAG knowledge base, built specifically around **wheat stripe/yellow rust** (*Puccinia striiformis* f. sp. *tritici*), matching the vision pipeline's actual target disease (confirmed directly from `segmentation-baseline/README.md`: *"Semantic segmentation of wheat yellow/stripe rust disease images"*) rather than wheat rust generically.

Unlike `rag_v2`, every row here has a `source_name` + `source_url` column pointing at a real, checkable source (CABI Compendium, CIMMYT-affiliated research, Washington State University's stripe rust extension program, Crop Protection Network, peer-reviewed journal articles). Numeric/quantitative claims (yield loss percentages, temperature ranges, protection durations) are cited to a specific source, not the "illustrative, rounded" style `rag_v2`'s own README explicitly disclaims for its numeric fields.

## Files (this installment)

- `disease_biology.csv` (6 rows) — pathogen identity, life cycle, spore dispersal, temperature requirements
- `symptoms_diagnosis.csv` (5 rows) — visual symptoms, growth-stage-dependent presentation, differential diagnosis vs. leaf rust and stem rust
- `epidemiology_races.csv` (6 rows) — PstS1/PstS2/Warrior aggressive race lineages, global spread history, specific resistance-gene virulence, current (2026) regional forecast as a live example
- `resistant_varieties_genes.csv` (6 rows) — all-stage vs. adult-plant resistance, CIMMYT's durable-resistance breeding strategy, pleiotropic multi-disease gene clusters (Lr34/Yr18 family), two specific named CIMMYT lines (Mucuy, Kijil) with their actual resistance loci
- `fungicide_treatment.csv` (8 rows) — strobilurin vs. triazole class use cases, application timing, protection duration by mode-of-action count, variety-rating-based decision rules, cultural practices
- `monitoring_economics.csv` (5 rows) — global/regional yield loss statistics, weather-based forecasting methodology

**42 rows total, all individually cited.**

## Scope and honesty about what this is (and isn't) yet

This is a **first installment**, not the finished "full" database. What's covered above is grounded in real research conducted this session. What's still needed before this reaches publication scale:

- **Regional variety recommendations beyond CIMMYT lines** — real PNW-specific, South Asian, East African, and Central Asian resistant variety names with their actual local resistance ratings (WSU publishes yearly trial tables with this data; not yet extracted into rows here).
- **Specific fungicide product/rate tables** — WSU's fungicide efficacy data lives in downloadable Excel/PDF reports (2001-2025), not on the webpage itself; those files haven't been pulled and parsed yet.
- **Deeper monitoring/forecasting methodology** — the actual WSU degree-day/moisture forecasting model mechanics, not just its output.
- **Regional distribution detail** — a dedicated file on major hotspot regions (East Africa, Central/West Asia, South Asia, China, US PNW, Australia) with region-specific epidemiology notes.
- **Ingestion into ChromaDB** — these CSVs exist on disk only; `database/load_wheat_rust_data.py` hasn't been pointed at this new folder yet, and `core/retriever.py`/the mobile app's bundled assets don't include it yet either.

## Relationship to existing corpus

`rag_v2`'s `wheat_rust_treatment_expanded.csv` and `wheat_varieties_expanded.csv` (49 rows total, currently what's bundled in `wheat_agent_mobile/assets/rag/`) are **not modified or superseded by this folder**. Real variety names and resistance gene designations in `rag_v2` are accurate per its own README; only its numeric fields (yield/cost/efficacy) are acknowledged as illustrative rather than cited. Whether `rag_v2` gets merged into, replaced by, or kept alongside this cited corpus is an open decision — not made yet.
