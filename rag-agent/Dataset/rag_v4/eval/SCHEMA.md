# RAGAS evaluation set — design

## Why this corpus makes a citable eval set

Every row in `rag_v4` is a claim verified against a source that was read
firsthand, with the source recorded. So a ground-truth answer is not an
annotator's opinion — it is traceable to a named, checkable source. That is
the property a reviewer will look for.

## Schema (`qa_pairs.csv`)

| Field | Purpose |
|---|---|
| `qid` | Stable id |
| `question` | The user query, phrased as a farmer or agronomist would |
| `ground_truth` | Reference answer, drawn only from the cited rows |
| `reference_context_ids` | `;`-separated corpus row ids the answer requires |
| `category` | See below |
| `region` | Which regional filter the query implies |
| `difficulty` | single_hop / multi_hop |
| `expected_behaviour` | For negative cases: what a correct system should do |
| `source_note` | Which verified source underwrites the ground truth |

## Categories

1. **`factual_single`** — one row answers it. Baseline retrieval quality.
2. **`factual_multi`** — needs 2+ rows (e.g. threshold + timing + product).
   Stresses `context_recall`.
3. **`region_sensitive`** — same question, different correct answer by
   country. E.g. Nativo 75 WG is 120 g/acre (PAU, India) but 65 g/acre
   (Pakistan). Tests whether region filtering is respected; a system that
   ignores `transfers_to_pakistan` fails these.
4. **`out_of_scope`** — the corpus deliberately does NOT know (PPE,
   re-entry, Pakistani PHI). Correct behaviour is to say so and defer to the
   label, not to invent. Tests `faithfulness` and refusal.
5. **`counter_parametric`** — the corpus documents a correction to a claim
   that is widespread in general web text and therefore likely present in an
   LLM's parametric memory. E.g. PBW 343 is widely described as breaking
   down to Yr9 virulence; the source says it *withstood* Yr9 via Yr27 and
   fell to Yr27 virulence. Measures whether retrieval actually overrides
   wrong prior knowledge — the most interesting axis for an LLM comparison.
6. **`numeric_precision`** — exact doses, PHIs, rates. Cheap to score
   automatically and unforgiving of hallucination.

## Metrics

Standard RAGAS: `faithfulness`, `answer_relevancy`, `context_precision`,
`context_recall`, `answer_correctness`. `reference_context_ids` supplies
the gold contexts that `context_precision`/`context_recall` need.

## Target size

~150-200 pairs for a credible published table, roughly: 40% factual_single,
20% factual_multi, 15% region_sensitive, 10% out_of_scope, 10%
counter_parametric, 5% numeric_precision. The seed file demonstrates the
shape of each category; scale after the approach is agreed.
