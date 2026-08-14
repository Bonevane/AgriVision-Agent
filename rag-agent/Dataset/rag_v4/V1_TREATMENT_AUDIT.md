# Audit of the original `wheat_rust_treatment.csv` (13 rows)

You asked me to verify these. Verdict per FIELD, since the schema is sound but the values are mixed.

## Field-level verdict

| Field | Verdict |
|---|---|
| `rust_type`, `disease_name` | **Keep.** Correct binomials. |
| `fungicide_active_ingredient` | **Keep.** All are real fungicides registered for cereal rusts. |
| `application_method` | **Keep.** 'Foliar spray' is correct for all. |
| `timing` | **Keep, with care.** 'At first sign of infection' / 'preventive at tillering' are consistent with verified sources — but vaguer than the growth-stage anchors (Feekes 8 / Zadoks 37) now in the corpus. |
| `application_rate` | **REJECT as written.** See below. |
| `preharvest_interval` | **REJECT.** Every row says 35 days. Kansas State EP130 gives 30 days for tebuconazole and Prosaro, 45 for Aproach Prima, and a growth-stage cutoff (Feekes 10.5) rather than a day count for Tilt and several others. A single 35-day value across all products is not real. |
| `efficacy_rating` | **REJECT.** '85%', '80%' etc. are the fabricated figures rag_v2's own README admits are illustrative. Real efficacy data is categorical (E/VG/G/F/P), not a percentage. |
| `cost_per_hectare` | **REJECT.** Invented, and in USD — wrong currency for the target region. |
| `resistance_genes` | **REJECT.** Same variety-gene errors corrected throughout rag_v4 (see `decisions.csv`). |
| `cultural_practices`, `environmental_conditions`, `notes` | **Mostly sound but redundant** — each is now a properly cited row in the corpus. |

## On `application_rate` specifically

v1 gives propiconazole as **125-250 ml/ha**. Verified sources disagree, and disagree with each other:

- Multan field trial (Pakistan): **625 ml/ha**
- PAU advisory (Punjab, India): **200 ml/acre** (~500 ml/ha)
- Plant Archives (Gujarat): **1 ml per litre of water** — a dilution, not an area rate

So v1's figure is roughly **2.5-5x lower** than any sourced rate I could find. Rates also depend on
formulation strength (25 EC vs other concentrations), which v1 does not record at all. That single
missing column is why its numbers can't be rescued.

## What replaced it

`treatment_application.csv` — same operational schema, verified values only, plus the columns v1 lacked:
`frac_group`, `mode_of_action`, `rate_basis`, `dilution`, `region_validity`, `source`, `confidence`.
14 rows: 4 Pakistan, 2 Punjab (India), 1 Gujarat, 7 US.

**`region_validity` is the load-bearing column.** 7 of 14 rows are US labels in fl oz/acre. Those must
never be served to a South Asian query — filter on this field before retrieval, not after.
