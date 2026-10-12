# RAG Dataset v2 (expanded, isolated from the original)

The original files in `Dataset/wheat_rust_treatment.csv` and `Dataset/wheat_varieties.csv`
are untouched — nothing in this folder modifies them.

- `wheat_rust_treatment.csv`, `wheat_varieties.csv` — exact copies of the originals, kept
  here for reference/diffing against the expanded versions.
- `wheat_rust_treatment_expanded.csv` — original 13 rows + 11 new rows (24 total). New rows
  add more real fungicide active ingredients per rust type (pyraclostrobin, metconazole,
  difenoconazole, fluxapyroxad, bixafen combinations, etc.) plus general rows on
  adult-plant/durable resistance, fungicide-resistance management, disease forecasting, and
  nitrogen management.
- `wheat_varieties_expanded.csv` — original 15 rows + 10 new rows (25 total). New rows are
  real, documented international wheat varieties (CIMMYT releases like Attila, Pavon 76,
  Borlaug100, and South Asian releases like Kiran, PBW 343, HD 2967, Sonalika), chosen to add
  variety in rust-resistance gene combinations, including a couple of historically important
  varieties that are now rust-susceptible (PBW 343, Sonalika) as useful contrast/check cases
  for retrieval testing.

**Caveat on precision:** resistance gene designations (Lr/Yr/Sr) and fungicide active
ingredients are real and documented in wheat pathology/breeding literature. Numeric fields
(exact yield potential, cost per hectare, efficacy percentages) follow the same illustrative,
rounded style as the original dataset — they're reasonable for RAG pipeline testing, not
citations to a specific verified field trial.
