# Publication track for 2027 (proposal, 7 Dec 2026)

*For Dr Momina, Zain and Danish. Proposed by Rafay; to be agreed before anything is run.*

## Why not ICDAR, and why not the current plan as it stands

ICDAR is a document-analysis venue (OCR, layout, handwriting, document understanding). ADRE got in
because EEG reports are documents. Our contribution is not about documents, so at ICDAR we would be
a weaker ADRE re-run with a "findings document" stretched to fit.

The current plan (`EXPERIMENT_PLAN.md`) is a solid applied study, but its novelty over ADRE,
Pezego-HITL and Provenance Before Prose is thin, and its headline needs an agronomist we do not
have yet. Its strongest result is one it treats as a side note:

> Asked to answer in Urdu, Gemma 4 E2B made **no tool calls in any of 30 cases**, so every
> tool-based design collapsed (`advisor` 0.07). Running the tools in English and translating only
> the answer recovered it (0.97 / 0.93).

That is a general NLP finding, not an agriculture one, and nobody has published it (below).

**Update after the full literature review (7 Dec, `LITERATURE_TRACK_2027.md`) and a re-parse of the
raw outputs (`harness/call_outcomes.py`):** the "0 of 30" is not plain abstention. On the `advisor`
design in Urdu, 0 cases have a parsed call, **4 write the call as text** (`get_spray_advice{rust_percent:0.35}`),
**14 name the right tool in prose without calling it** ("I will have to call get_spray_advice",
"you should call get_spray_advice"), and 12 make no call at all; in English 25/30 make a parsed call.
So in Urdu the model usually still knows *which* tool it needs but no longer *acts*: it narrates the
call or hands it to the user. The paper's claim is therefore a **taxonomy of how small models fail to
act in lower-resource languages** (no call / narrated call / text-format call / malformed call /
wrong-language arguments), not "first to find language-induced tool failure", which closer reading of
prior work rules out. It is
also the one thing we can study better than almost anyone: we have an on-device Urdu agent, the
compression pipeline, a phone energy/memory protocol and native Urdu speakers.

## The paper

**Working title:** *Asked in Urdu, the Agent Stops Acting: Language-Induced Tool Abstention in Small
On-Device Language Models.*

**Claim to test:** small (≤4B) instruction-tuned models, the ones that fit on phones, silently stop
calling tools when the conversation is in a lower-resource language, answering from memory instead.
This is a different failure from the one larger models show (wrong-language parameter values), it
is made worse or better by the compression that on-device deployment needs, and it has cheap fixes
whose real cost can be measured on the phone.

### What is already published, and the gap

| Work | What it covers | What it does not |
|---|---|---|
| Lost in Execution (Luo et al., ACL 2026, arXiv 2601.05366) | BFCL with Chinese, Hindi, Igbo queries; 8B–80B and GPT-5 models; main failure = parameter values in the user's language; pre-/post-translation fixes | No model ≤4B; no on-device or compressed models; **no "no call" error category**; question language and answer language not separated |
| BFCL-Hi (Hindi BFCL, arXiv 2508.19831) and Arabic Prompts with English Tools (2601.05101) | Translated function-calling benchmarks | No Urdu or Roman Urdu; accuracy, not abstention; no compression |
| English is Not All You Need (2604.13286) | Multilingual post-training data and API calling; ≤1B models hurt by many languages | Training mixtures, not deployed models' behaviour |
| ACBench (ICML 2025, 2505.19433), ACE-Compression (2610.27913) | How quantization/pruning change agentic abilities | English only; no low-resource languages; no on-device measurement |
| The Vocabulary Tax (2611.19913) | Vocabulary trimming for deployment | Not tool use, not measured on a phone |
| ADRE, Pezego-HITL, Provenance Before Prose, DG-EVAL | Grounded report/advice generation | Not about language-induced tool failure |

Closer prior work found in the full review (details and evidence levels in `LITERATURE_TRACK_2027.md`):
Mukherjee, Bali & Sitaram (COLM 2026, 2608.11110) report a frontier model emitting no tool call on
~21% of hard low-resource Indic tasks, in a forced-tool English scaffold (their only small model,
Gemma-3-4B, kept calling); MASSIVE-Agents has Urdu/Hindi scores for Llama 3.2 1B/3B (Urdu 6.3 vs
English 18.4) but counts text answers as syntax errors; Ersoy et al. (2509.20957) show lower tool
recall in Arabic (7–9B); Nawal et al. (2610.23093) find 3–14B models *do* call tools on ~96% of
benign Hindi requests (single tool, URL cue) — counter-evidence we must explain. Roman Urdu tool use
has no prior work. **Before writing, redo this search** for anything after Dec 2026.

### Research questions

1. **Prevalence.** How often do small open models make no tool call when the same request comes in
   Urdu, Roman Urdu or Hindi instead of English, with everything else fixed? Hindi and Urdu are close
   to one spoken language in two scripts with very different web resources; Roman Urdu is the same
   language in Latin script. Together they separate *language*, *script* and *resource level*.
2. **Cause.** Which part triggers it? A factorial design over the language of the question, the
   language the model is told to answer in, and the language of the system prompt and tool
   descriptions. Mechanism: the model's probability of opening a tool call at the decision step,
   tracked across conditions (logit-level, on the cluster).
3. **Compression.** Do the steps that put a model on a phone (4/8-bit quantization, vocabulary
   trimming, layer and width pruning, distillation healing) increase abstention more in Urdu than in
   English? Our width-pruned Gemma kept its KL score but stopped calling tools (14/20): do
   perplexity/KL-style compression metrics miss this, and more so for Urdu?
4. **Fixes and their phone cost.** English pivot (tools in English, answer translated: the app's
   design), forcing a call (`tool_choice=required`/constrained decoding), few-shot tool examples,
   claim-locked answers, and distillation on Urdu tool-use transcripts (our heal pipeline). Each
   measured for accuracy and, on the phone, for latency, peak memory and energy with the
   pre-registered protocol in `mobile-app/POWER_LLM_PROTOCOL.md`.

### Contributions (if the results hold)

1. An Urdu / Roman Urdu tool-use set scored by *outcome type* (not just accuracy): our farm-advisor
   set plus a translated, natively checked general function-calling subset. Not "the first Urdu
   function-calling benchmark": MASSIVE-Agents (Findings of EMNLP 2025) already has Urdu items,
   scored only as right/wrong. Roman Urdu is new.
2. Evidence of language-induced tool abstention across small model families, with the factor that
   drives it.
3. The interaction between compression and this failure, including where standard compression
   metrics fail to predict it.
4. Fixes ranked by accuracy and by measured on-phone cost; plus the deployed app as a case study.

### Benchmarks

| Set | Items | Languages | Status |
|---|---|---|---|
| Farm cases (`cases/`) | 150 (30 dev / 120 test), each with a tool-requiring question | EN, UR; **add Roman Urdu** | Built; Roman Urdu to write |
| Advisor scenarios | 24 dev + 24 held-out | EN, UR, some Roman Urdu | Built |
| General function calling | ~400 items from BFCL's simple / multiple / parallel / **irrelevance** categories (irrelevance measures the opposite error: calling when it shouldn't) | EN; translate to UR, Roman UR; reuse BFCL-Hi for Hindi | To build |

Translation: machine draft, then two native speakers correct and rate each item (Zain plus one
more); report agreement. Tool names and descriptions stay in English in the main condition and are
translated in the factorial condition.

### Models

Gemma 4 E2B and E4B; Qwen3 0.6B / 1.7B / 4B; Llama 3.2 1B / 3B; Phi-4-mini (3.8B); SmolLM3 (3B);
Granite 4.0 tiny. Run on the Mac (M2 Pro, 16 GB) through llama.cpp/Ollama at 8-bit and 4-bit; Gemma
also on the phone through LiteRT-LM (the app's runtime); logit analysis on the RPTU cluster in
full precision. An 8B model (Qwen3-8B, Llama-3.1-8B) as a bridge to Lost in Execution's results.

### Metrics

Per item: called a tool or not (**abstention rate**, the headline), right tool, right arguments
(BFCL's AST check), answer correct (farm set: decision against the rules, as now), over-calling on
the irrelevance set. Paired comparisons by item: exact McNemar for rates, bootstrap CIs, Holm
correction across models. Phone cost: the ODPM protocol, 5 runs per configuration.

## Go/no-go pilot (first, one week)

Before building anything new: the 30 dev farm cases and the 24 dev scenarios, EN vs UR, on 4 small
models besides Gemma (Qwen3-1.7B, Qwen3-4B, Llama-3.2-3B, Phi-4-mini).

- **Go** if at least two other families show an abstention gap of 20 points or more between English
  and Urdu: the paper is about a general failure.
- **Reframe** if only Gemma shows it: the paper becomes "compression and language in an on-device
  agent" (RQ3 + RQ4 lead, Gemma as the case), a smaller but still sound contribution.
- Write the pilot's decision rule into this file before running it (as with the power protocol).

## Venue and timeline

ARR dates to confirm on aclrollingreview.org/dates before planning around them.

| Target | Deadline | Fit |
|---|---|---|
| **ACL 2027 via ARR (recommended only for a short paper, if the pilot is clearly "go")** | 4 Jan 2027 (official ACL 2027 call) | 4 weeks away. Possible for a 4-page short paper on RQ1+RQ2 with the farm set; too little time to validate a translated benchmark properly. |
| **Main target: the next ARR cycle (expected Feb–May 2027), committed to EMNLP 2027 or ACL/EMNLP Findings** | Check ARR dates | Full long paper, all four RQs, released benchmark. |
| Fallback: a multilingual or low-resource workshop at ACL/EMNLP 2027 (e.g. MRL, LoResLM) | Their CFPs | If results are partial. |

**Second, applied paper (needs the agronomist):** the existing plan's locked vs checked vs prompted
advice, vision-error propagation (E2) and expert audit of the rules, for *Computers and Electronics
in Agriculture* (journal, rolling submission) or ACM COMPASS 2027 (no 2027 call found yet). This keeps
the agriculture work publishable without depending on it for the main paper.

## Who does what

| Person | Role |
|---|---|
| Rafay | Lead: harness extensions, model runs, analysis, phone measurements, writing |
| Zain | Urdu and Roman Urdu translation and native checking; second checker to find; error analysis of Urdu answers |
| Danish | RQ3: compression variants (quantization levels and his methods), and the KL/perplexity-vs-tool-use analysis |
| Dr Momina | Positioning, venue choice, author list, writing review |

## Rough plan (main target)

| Weeks | Work |
|---|---|
| 1 | Pilot and go/no-go; extend the harness to report abstention; pick the BFCL subset |
| 2–4 | Translation and native checking; full RQ1 runs; factorial design (RQ2) |
| 4–6 | Compression variants (RQ3); logit analysis on the cluster |
| 6–8 | Fixes (RQ4), including Urdu tool-use distillation; phone cost runs |
| 8–10 | Writing, release package (benchmark, code, prompts), internal review |

## What we already have that a reviewer will value

- On-device numbers no comparable paper has: whole-app peak memory and ODPM energy per question,
  with a pre-registered protocol and documented deviations.
- A working deployed agent and a frozen held-out set that was never used for tuning.
- The full compression pipeline with every heal diff kept (`~/models/gemma4/diffs`), so every
  compressed variant can be rebuilt.
