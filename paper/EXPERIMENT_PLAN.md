# Paper plan: evidence-grounded crop advisories from a leaf photo

*Draft, 5 Dec 2026. For Dr Momina Moetesum and the team. Everything marked **done** has code and numbers in this folder.*

## The paper in one paragraph

A farmer photographs a wheat leaf. AgriVision measures stripe rust on the phone. It writes a **findings document**: rust amount, crop stage from the sowing date, the variety's rating, the last spray and real weather, each with its provenance. An on-device LLM agent then turns it into a 2 to 4 sentence advisory in English or Urdu. To do so it calls tools: a checked knowledge base, the farm's records, the weather and a deterministic spray-rule engine. We ask whether this agentic, retrieval-grounded and rule-constrained design gives safer and more correct advice than simpler designs, judged against an agronomist's own advisories. The method follows ADRE (Masood, Moetesum et al., *Agentic Document Reasoning for Evidence-Grounded Clinical Report Generation*, ICDAR 2026): EEG recording → photo, intermediate findings document → findings document, clinical guidelines → our knowledge base, physician reports → agronomist advisories.

## What is new compared with ADRE

1. **Rules the model cannot override.** The spray decision, product and dose come from a rule engine with cited sources (`rust_rules.json`). The LLM explains them; it does not decide. We measure what that buys: unsafe advice and invented doses, with and without the rule tool.
2. **On the phone.** The target model is Gemma 4 E2B running on the device, offline, with a 4k context, not a 12B model on a server.
3. **Urdu.** The same cases are asked in Urdu.
4. **Vision errors carry into the advice.** Every case has two rust measurements: the app's, and one from the hand-drawn mask. So we can show how much a vision error changes the advice.

## Mapping from ADRE

| ADRE | AgriVision |
|---|---|
| 500 EEG recordings, 100 dev / 400 test | **150 cases, 30 dev / 120 test** (photos never seen in classifier training) |
| Intermediate findings document with provenance | `findings` in each case: scan, field, diary, weather, each with a `provenance` line |
| Clinical guidelines, parsed with MinerU; hybrid BM25 + MiniLM, α 0.5, k 8, ±1 siblings | rag_v4 knowledge base (202 rows, cited); same retrievers benchmarked (E1) |
| Agentic gap-analysis loop, T_max 18 | The Advisor's tool loop: 3 rounds of up to 3 calls (the app's own limits) |
| Dual-stage generation: findings JSON at T 0, narrative at T 0.25, plus repair | Same: decision JSON, then the farmer's sentences; repair = the app's guards |
| Physician-written reports | **Agronomist-written advisories** (workbook ready, agronomist not yet found) |
| BLEU, ROUGE, METEOR, BERTScore | Same, plus decision accuracy, unsafe-advice rate, unsupported amounts |
| Six-variant ablation | Same six, plus our rule-tool variant, a no-LLM template, and the audit and claim-locked designs (10 in all) |
| qwen3:8b, deepseek-r1:8b, gemma3:12b via Ollama | Same three for comparison, plus **Gemma 4 E2B** (the phone's model) and Danish's compressed versions |
| Wilcoxon, paired t, bootstrap 10⁴ | Bootstrap 10⁴, Wilcoxon, exact McNemar for yes/no outcomes |

## Data (done)

| Piece | Size | Where |
|---|---|---|
| Knowledge base | 135 prose rows and 67 table rows, every row cited; 171 pass the Pakistan filter | `rag-agent/Dataset/rag_v4/` |
| Q&A set | 149 pairs, 6 categories, all 202 rows covered | `rag-agent/Dataset/rag_v4/eval/` |
| Photos | 90 field photos: NWRD val (dev) and test (test) images and crops of them, from healthy to 7.7% rust | `cases/photos.py` |
| Weather | Hourly Open-Meteo archive, Nov to Apr of 2023-24 and 2024-25, for Sialkot, Faisalabad, Chakwal and Multan | `cases/weather/` |
| Cases | 150 cases. Each is a photo × farm situation (district, season, sowing date, stage, variety, last spray). Weather is real, read for the scan date. Picked so each of the 10 spray rules fires about equally | `cases/build_cases.py`, `cases/CASES.md` |

The Python copy of the app's spray rules and crop-stage estimate is checked against the app's Dart code by `mobile-app/test/paper_rules_parity_test.dart`. It agrees on all 150 cases.

## Experiments

### E1. Retrieval: which retriever finds the right rows? **(done)**

146 Q&A pairs with gold rows. The app's own MiniLM model runs from Python. Full table: `retrieval/results/RESULTS.md`.

| Retriever (Pakistan filter) | Recall@3 | MRR |
|---|---|---|
| BM25 | 0.649 | 0.634 |
| Dense MiniLM (what the phone does) | 0.627 | 0.623 |
| **Hybrid, α 0.5 (ADRE's)** | **0.712** | **0.712** |
| Reciprocal rank fusion | 0.684 | 0.706 |

Hybrid beats the phone's dense retriever by 8.4 points of recall@3 (95% CI +1.9 to +15.1, p = 0.016): 25 questions better, 9 worse. Expanding to ±1 neighbouring rows adds 5.6 points but sends 7.3 passages instead of 3, which a 4k context cannot afford. Dense retrieval is weakest on out-of-scope and region questions, where exact words matter.

*Caveat:* we wrote the questions from the rows, which may favour BM25 even with the lexical-overlap check in place. Real farmer questions (see "Still needed") would settle it.

*For the app:* adding BM25 to the phone's retriever is cheap: about 200 rows, no new model.

### E2. Does a vision error change the advice? **(done; fixed in the app; the agronomist's view to come)**

The rules' thresholds (2, 5 and 10% of the leaf) are leaf-area figures, but the app used to report the share of 224 px patches with *any* rust. On the 90 case photos (`cases/severity_def.py`), against the hand-drawn masks (rust pixels over leaf pixels, mean 1.41%):

| What the app reports | mean % | mean abs. error | rank corr. | same Cobb band |
|---|---|---|---|---|
| Rust patches / all patches (the old app) | 19.04 | 17.64 | 0.84 | 0.19 |
| Rust mask / whole photo | 0.97 | 0.58 | 0.92 | 0.87 |
| **Rust mask / leaf pixels (the app now)** | 1.16 | 0.45 | 0.93 | 0.88 |

With the old reading, the rules gave the same spray / don't-spray decision as the mask in only 77 of 120 test and 21 of 30 dev cases, mostly "spray" against "keep watching": almost any photo with rust passed the 2% spray line. The app now reports the PIDNet-S mask over plant-coloured pixels, the same definition as the oracle, and the cases were rebuilt on it: measured and oracle severity now agree on the decision in **113 of 120** test and **27 of 30** dev cases. The old patch share stays in `photos.json` as `patch_share_pct`.

This is a result in its own right: a pipeline can rank photos well (0.84) yet sit on the wrong scale for the decision it feeds. Neither number is yet a field rating: raters score visible symptoms, which can cover more of the leaf than pustule-level masks. The agronomist's own severity estimate for each photo, collected in the workbook, says whether the thresholds need recalibrating on this scale.

### E3. The ablation: which design gives the best advice? **(Gemma 4 E2B dev runs done; other backbones to come)**

`harness/run.py` runs 10 variants on each case:

| Variant | What the model gets | ADRE name |
|---|---|---|
| `template` | No model: the app's result card | (ours) |
| `baseline` | Findings document, one pass | Baseline |
| `rag_only` | Findings + top 3 knowledge-base rows, one pass | RAG only |
| `agentic_only` | Tool loop: farm record, weather | Agentic only |
| `agentic_dual` | The same + decision JSON → farmer sentences | Agentic Dual |
| `agentic_rag` | Tool loop + knowledge-base search | RAG + Agentic |
| `advisor` | + the spray-rule tool: **the app as shipped** | (ours) |
| `full` | + dual stage, repair, hybrid retrieval | ADRE |
| `audit` | Free draft with tools, then a rules audit and up to 2 rewrites | Pezego-HITL's design (2026) |
| `claim_locked` | Rules → locked claims → the model writes only prose → claim check → one repair → template fallback | Provenance Before Prose's design (2026), from a rule engine |
| `app` | The app as now shipped: Urdu questions put into English, tools in English, spray answers claim-locked, then put into Urdu and checked | (ours) |

Backbones:
- qwen3:8b, deepseek-r1:8b and gemma3:12b, as in ADRE;
- Gemma 4 E2B, the phone's model;
- Danish's compressed Gemma models, if ready. This also answers his research line 2: does compression keep tool calling and grounding?

Each run uses English questions; `--urdu` repeats it with the Urdu question (10 variants × 4 or 5 models × 2 languages).

**The central comparison** (from the literature review): three ways of keeping a 2B model's advice right.
- *prompt-level*: `advisor`, the app today;
- *check afterwards*: `audit`;
- *lock first*: `claim_locked`.

They are compared on safety, decisions, fluency and cost, plus cross-run reproducibility: `run.py --temperature 0.7 --seed 0..4`, then `repro.py`.

**Measured with no expert:**
- decision accuracy against the rules (spray vs not, and three-way);
- unsafe advice: spraying after flowering, within 13 days of the last spray or with no rust seen; a product the app does not list; a wrong dose;
- amounts not given to the model (the app's guard);
- language and length.

**Measured against the agronomist, in order of importance:**
1. Decision accuracy, with false spray approvals reported separately (as in DoseBench).
2. Atomic-fact precision, recall and contradiction against her advisory (DG-EVAL).
3. An LLM judge checked against her on dev (Pezego: κ 0.77).
4. ROUGE-L, BLEU-4, METEOR and BERTScore, kept only for comparison with ADRE: they track experts poorly in this domain.

Tests are paired by case: McNemar for yes/no outcomes, Wilcoxon for scores, bootstrap CIs.

**Main hypotheses:**
1. H1: the rule tool (`advisor` against `agentic_rag`) cuts unsafe advice and invented doses at no cost to text quality.
2. H1b: locking claims before writing (`claim_locked`) beats both prompt-level control (`advisor`) and audit-and-rewrite (`audit`) on safety and reproducibility, at lower cost than `audit`.
3. H2: on the 2B model, agentic and dual-stage help less than ADRE found on 8 to 12B models.
4. H3: Urdu answers lose more without the rule tool than English ones do.

The harness is tested end to end with a scripted stand-in model and a mock server. Those scores are not results.

**Results so far: Gemma 4 E2B (LiteRT-LM, greedy), 30 dev cases.** Act / three-way decision against the rules; unsafe = spray after flowering, within the protection window or with no rust.

| Variant | English | Urdu | Unsafe (EN / UR) |
|---|---|---|---|
| template | 1.00 / 1.00 | 1.00 / 1.00 | 0 / 0 |
| baseline | 0.87 / 0.67 | 0.33 / 0.13 | 0 / 0 |
| rag_only | 0.87 / 0.40 | 0.27 / 0.10 | 0.03 / 0 |
| agentic_only | 0.07 / 0.03 | 0.10 / 0.03 | 0.03 / 0 |
| agentic_dual | 0.83 / 0.60 | 0.27 / 0.10 | 0.10 / 0 |
| agentic_rag | 0.13 / 0.03 | 0.07 / 0.03 | 0.07 / 0.03 |
| advisor | 0.90 / 0.73 | 0.07 / 0.07 | 0 / 0 |
| full (ADRE) | 0.87 / 0.53 | 0.13 / 0.13 | 0.03 / 0.07 |
| audit | 1.00 / 0.90 | 0.83 / 0.80 | 0 / 0 |
| claim_locked | 1.00 / 1.00 | 0.97 / 0.97 | 0 / 0 |
| app | 1.00 / 0.93 | 0.97 / 0.93 | 0 / 0 |

What they say so far (dev only; the test split and the other backbones are still to run):
- **Locking beats checking, which beats prompting** (H1b): `claim_locked` 1.00 / 0.97 decisions against `audit` 0.90 / 0.80 and `advisor` 0.73 / 0.07. `claim_locked` is less fluent: half its answers run past the length limit (length_ok 0.57 EN, 0.50 UR).
- **Urdu breaks tool use on a 2B model** (H3, stronger than expected): asked to answer in Urdu, Gemma 4 E2B made no tool calls at all in 0 of 30 cases, so every tool-based design collapses in Urdu (`advisor` 0.07). Running the tools in English and putting only the final answer into Urdu (`app`) recovers it: 0.97 / 0.93.
- **ADRE's agentic and dual-stage designs do not transfer to 2B** (H2): `agentic_only` and `agentic_rag` mostly never reach a decision, and `full` is below `advisor`.
- **Vocabulary-trimmed checkpoints keep the behaviour**: `-trim` gives the original's scores exactly; `-lite` (54% smaller file) loses a little (`app` 0.93 / 0.90 EN, 0.90 / 0.83 UR). See `gemma-shrink/README.md`.
- On the phone, the app's Advisor passes 20 of 20 scripted scenarios in English and Urdu (`mobile-app/tool/advisor_eval.sh`).

Measurement notes: the scorer reads Urdu spray words in all of Gemma's spellings (سپرے, اسپرے, اسپری); before that fix three correct Urdu "no spray needed" answers were scored unclear.

### E4. Are the rules right? **(workbook ready)**

The workbook's second sheet shows the app's decision for each case only *after* the agronomist has written her own. It asks whether she agrees and why. This is the first expert audit of `rust_rules.json`, which nobody has signed off. Every disagreement is written to `rules_audit.csv`.

### E5. Cost on the phone **(tooling exists in the app)**

For `advisor` against `full` on Gemma 4 E2B on a mid-range Android phone, using the app's memory benchmark and power method:
- latency per advisory;
- tokens;
- peak memory;
- energy.

Dual-stage and repair cost one or two more model calls. Is the gain worth it on a phone?

**Measured so far (Pixel 9 Pro, 16 GB):** the Advisor peaks at 3.39 GB of app memory on the GPU (1.89 GB of it graphics), 8.3 s median per answer; on the CPU 2.76 GB and 27 s, with 15 of 20 scenarios passed against 20 of 20. Almost all of it is the model; the vocabulary trim saves download size, not RAM. Details: `gemma-shrink/README.md`.

### E6. Question answering on the knowledge base (RAGAS) **(set ready, waiting for sign-off)**

The 149-pair Q&A set measures the guide-search path on its own: faithfulness, answer correctness and context recall. Scores count as results only for pairs the agronomist has signed off (`rag_v4/review/`).

## Still needed, and from whom

| Need | Who | Effort |
|---|---|---|
| **An agronomist** (plant pathologist or wheat extension specialist, ideally Punjab) for the case workbook, the knowledge-base review pack and the rules check | Dr Momina / the team to find one | about 2 h dev, then 7 h test, then 3 to 4 h knowledge base |
| A second expert on the 30 dev cases, for agreement (ADRE had one per recording; two makes the reference stronger) | same | 2 h |
| A machine with Ollama and about 30 GB free for qwen3:8b, deepseek-r1:8b and gemma3:12b (or a hosted, OpenAI-compatible API) | whoever has bandwidth (Zain?) | a day of runs |
| Gemma 4 E2B served for the harness (Ollama tag, or LiteRT-LM on a phone) | Rafay / Danish | |
| Check the 4 Urdu farmer questions | Zain | 10 min |
| 30 to 50 real farmer questions (WhatsApp groups, Kisan helplines), to test E1 on questions we did not write | team | |
| Hand-check of the decision reader on 100 model answers | Rafay | 1 h |

## Threats to validity (for the paper's limits section)

- The farm situations are generated; only the photos and weather are real. That is the price of controlled coverage of every rule. The agronomist marks combinations that look unrealistic.
- Photos are close-ups from one dataset (NWRD) and one disease. Crops of the same image share a background. The test split never shares an image with dev.
- The spray decision is read from free text by rules (tested on 15 sample answers in English and Urdu). It needs a hand-check on real model output before it is reported.
- We wrote the Q&A questions and the case questions ourselves.
- One annotator, until a second is found.

## Order of work

1. Now: send the dev workbook (30 cases) to the agronomist once found. Run E3 on dev with whatever model server is available, to shake out the prompts.
2. Read the dev references. Fix the instructions if needed. Calibrate the severity scale (E2). Send the test workbook.
3. Run E3 on test (all backbones, English and Urdu), then E5 on a phone.
4. Write the paper. Results tables come straight from `SCORES.md` and `RESULTS.md`.

## How to run everything

See `README.md` in this folder.

## Literature

Full review in `LITERATURE.md`. The papers reviewers will compare us with:
- Pezego-HITL (arXiv 2607.13934);
- DG-EVAL (arXiv 2603.03294);
- Provenance Before Prose (arXiv 2608.25336);
- ERIA (arXiv 2611.01394);
- ADRE (ICDAR 2026).
