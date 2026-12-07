# Novelty threats, full-text check: do small on-device models stop calling tools in Urdu/Hindi?

Claim being tested: small (≤4B) instruction-tuned on-device models (e.g. Gemma 4 E2B) stop calling tools entirely, answering from memory in plain text, when (a) the conversation is in a lower-resource language (Urdu, Roman Urdu, Hindi) or (b) they are told to answer in that language. An English pivot (tools in English, answer translated) restores tool calling.

Access summary (checked 7 Dec 2026):
- Mukherjee et al. 2608.11110: full text read (arXiv HTML plus the full PDF extracted locally, including appendices F, G, J, N, T and the small-model appendix).
- BabelArena 2609.23490: arXiv HTML full text read through the WebFetch summariser. Per-language error shares exist only as figures, so they could not be read as numbers.
- MASSIVE-Agents (ACL Anthology 2025.findings-emnlp.1099): full PDF extracted locally, including appendix Tables 1–9. No arXiv ID was needed.
- Nawal et al. 2610.23093: arXiv HTML read in two passes covering main text and appendices D.3, E.2, E.3 and E.6. Per-model benign tables are not in the paper; only group averages are given.
- Santillana 2610.02142: arXiv HTML read for the first ~100k of 233k characters (abstract, method, main results). The later appendices were not read.

## Q1. Mukherjee, Bali, Sitaram (COLM 2026, arXiv 2608.11110), "Actions Speak Louder than Words: Measuring Cross-Lingual Policy Retention in Tool-Using Agents"

### Takeaway
This is the closest paper. It does observe one model (a frontier Qwen3, not a small model) emitting "no tool call at all" on about 21% of its hardest benchmark, concentrated in low-resource Indic languages. It also includes Urdu, Hindi and one ≤4B model (Gemma-3-4B). But it never reports no-call rates per language for the small model. It forces tool use with an English ReAct scaffold ("Do NOT give direct answers without tools"), never separates request language from answer language, and uses symbolic, never-executed tools on NLP benchmarks. It is about action-sequence invariance, not abstention.

### Cited Findings
- **Models (8):** main suite Gemma-3-27B, Sarvam-M (24B, Indic-specialised), Qwen3-235B-A22B, Llama-4-Maverick (17B active, 128 experts), GPT-OSS-120B. "To locate the boundary" they add Gemma-3-4B ("same family and recipe, 6.75× smaller"), Qwen3-8B and Aya-Expanse-8B. Gemma-3-4B is the only model ≤4B. No Gemma 3n, Gemma 4, Llama-3.2-1B/3B or Qwen ≤4B. — [arXiv 2608.11110 §2](https://arxiv.org/pdf/2608.11110)
- **Languages:** 41 languages, 17 families, 16 scripts. Appendix F explicitly lists "hi Hindi Indo-Aryan Devanagari" and "ur Urdu Indo-Aryan Arabic", plus Sindhi, Kashmiri, Punjabi, Bengali and others. There is no Roman Urdu or other romanised arm. — [arXiv 2608.11110 App. F](https://arxiv.org/pdf/2608.11110)
- **Benchmarks:** FLORES-200, XQuAD, XNLI, Belebele, XCOPA and a synthetic suite (100 tasks × 23 languages, generated and translated with gpt-5-mini). In total 5,776 tasks and 2,382,875 rollouts. — [arXiv 2608.11110 §2, App. F.5](https://arxiv.org/pdf/2608.11110)
- **Tools and scaffold:** the scaffold is English and fixed: "You are an agent that solves tasks using tools", with tools Search, Calc, Translate ("Translate text to English"), Summarize and Finish, and the rules "You must use tools for reasoning" and "Do NOT give direct answers without tools". Only the Task field is in the target language. "Tools are symbolic: calls are parsed and compared but never executed." So the English-tool, native-task setup is already the default, and tool use is explicitly forced. — [arXiv 2608.11110 App. T, §2](https://arxiv.org/pdf/2608.11110)
- **No-tool-call finding:** "The empty-trace rate … is itself a finding, collapsing deterministically for low-resource languages. One model emits no tool call at all on a fifth of the hardest task family … on low-resource Indic languages, 22 of 23 affected." It adds: "the model does not act differently, it fails to act at all." — [arXiv 2608.11110 §6](https://arxiv.org/pdf/2608.11110)
- **Which model:** Appendix N identifies it as the "Qwen3 synthetic cell", with a "20.7–21.1% empty rate there [that] is the pre-existing low-resource adherence collapse", stable across ablation arms. Appendix J.1 says "Empty traces are 0% in every cell except Qwen3's synthetic (21%…)". This Qwen3 appears to be the main-suite Qwen3-235B-A22B, a large MoE, not a small model. — [arXiv 2608.11110 App. N, J.1](https://arxiv.org/pdf/2608.11110)
- **Other empty or parse-failure rates (by model, not by language):**
  - GPT-OSS-120B: "no parseable trace on 76.4% of its rollouts". It "answers in prose that names the tool" ("We will use Translate."), which is a parser artifact.
  - Aya-Expanse-8B: task-weighted empty-trace rate 31.2% (FLORES-200 86.3%, synthetic 82.1%, XNLI 20.4%, XQuAD 14.0%, Belebele 11.9%, XCOPA 9.5%).
  - Gemma (temperature ladder): "0.04% empty-trace rate throughout".
  - Llama-4: 173/173 identical empty counts on synthetic.

  — [arXiv 2608.11110 §6, App. small-model section, Fig. 3](https://arxiv.org/pdf/2608.11110)
- **Gemma-3-4B specifically:** reported only as retention (pooled Ĩ 0.6259 [0.6192, 0.6323] vs frontier band [0.708, 0.733]). Gating to cells with ≤5% empty moves it only to 0.6307 "(5/6 cells retained)", so Gemma-3-4B is essentially tool-adherent in this forced-tool scaffold. No per-language empty rate is printed for it. — [arXiv 2608.11110 small-model appendix](https://arxiv.org/pdf/2608.11110)
- **"Below ~10B" claim:** this concerns variance of action-policy retention, not abstention. "At least two of the three fall outside the band". After chance correction, "Gemma-3-4B 0.155 lands inside the band and Qwen3-8B 0.109 falls below it", which is "the opposite of what a scaling account predicts". — [arXiv 2608.11110 small-model appendix](https://arxiv.org/pdf/2608.11110)
- **English routing:** Translate is the most-used tool for every compliant model. Thought text is ≈99% ASCII "even on Devanagari input". Qwen3 uses Translate for 50.5% of calls versus 18.0% for Sarvam-M. Instructions to reason natively are followed on fewer than 1% of rollouts (Gemma 0.79%, Sarvam 0.08% non-Latin thoughts). — [arXiv 2608.11110 §5, App. N](https://arxiv.org/html/2608.11110)
- **Query vs response language:** not separated. The interventions are Translate removed, Translate mandated first, reason in English vs natively, and few-shot exemplars. There is no "answer in Urdu/Hindi" condition, and the final Finish(answer) language is not controlled or analysed. — [arXiv 2608.11110 App. T](https://arxiv.org/pdf/2608.11110)
- **Mitigation:** a mandated "Translate first" rule (compliance 98.7–99.6% in three models, 81.4% in Sarvam-M). Its benefit is "monotone in head-room" and was pre-registered. The authors say they offer no general prescription. Worked exemplars fix GPT-OSS parse adherence (26× accuracy) but not invariance. They recommend treating models with more than ~20% parse failure as unranked. — [arXiv 2608.11110 §5–6](https://arxiv.org/html/2608.11110)

### Inferences
- The paper documents the phenomenon class ("fails to act at all" in low-resource Indic languages) but in a frontier MoE under an English scaffold that forbids direct answers. That makes it the strongest prior-art citation, and the proposed paper should cite it as such.
- Its ≤4B model (Gemma-3-4B) looks tool-adherent under forced-tool prompting. That fits the proposed paper's claim only if abstention appears when tool use is optional (a native function-calling API with tool_choice=auto), and/or under an answer-in-language instruction. This is a natural differentiator.
- Its "Translate-first" mandate is a form of English pivot, but applied inside the agent loop and evaluated on invariance, not on recovering tool calls.

### Gaps
- No per-language empty-trace table is given for any model, so Urdu-specific and Hindi-specific no-call rates cannot be extracted.
- The paper does not name which "low-resource Indic languages" make up the 22/23 cases.
- The identity of "Qwen3" in the synthetic cell is inferred to be the 235B model from context (main-suite plus length-manipulation pairing with Gemma). It is not stated verbatim.

**Verdict:** partially overlaps. It shows that tool calls vanish for low-resource Indic languages in one frontier model and includes Urdu, Hindi and Gemma-3-4B. It does not show ≤4B models abandoning tools, gives no per-language abstention rates for small models, has no answer-language condition, uses forced tools rather than optional tools, and uses Translate-first rather than a full English pivot.

## Q2. BabelArena (arXiv 2609.23490), Kuang et al., "A Large-Scale Multilingual Benchmark for LLM Agents"

### Takeaway
BabelArena evaluates only five frontier API models across 23 languages, including Hindi but not Urdu. "Missing required calls" appears only as a share of failures for one model, with no per-language or per-size no-call rate. It does not threaten the small-model abstention claim.

### Cited Findings
- **Scale:** 16,146 instances from 702 canonical tasks, 4 benchmark families (VitaBench, DeepPlanning, τ³-Bench, ClawEval), 13 domains, 23 languages. — [arXiv 2609.23490](https://arxiv.org/abs/2609.23490)
- **Models:** Claude-Opus-4.8, GPT-5.6-Terra, Gemini-3.1-Pro, Qwen-3.7-Max and Qwen-3.8-Max. All are frontier models with no parameter counts and none plausibly ≤4B. — [arXiv 2609.23490 HTML](https://arxiv.org/html/2609.23490)
- **Languages:**
  - High: en, zh, ja, fr, ru, ar, es.
  - Medium: ko, id, **Hindi**, th, he, tr, vi, ms.
  - Low: be, Eastern Panjabi, kk, km, my, lo, ta, te.
  - **No Urdu.**

  — [arXiv 2609.23490 HTML](https://arxiv.org/html/2609.23490)
- **Error taxonomy:** 1,600 failed VitaBench trajectories, 8 categories and 39 subtypes. Outcome errors are the largest category (46–58%). For GPT-5.6-Terra, tool-use errors are 27% and "missing required calls" are 22% of failures, its most common subtype. Lower-resource languages (Thai, Tamil) show "larger shares of tool-use and control-flow errors", but per-language percentages appear only in figures. — [arXiv 2609.23490 HTML](https://arxiv.org/html/2609.23490)
- **Language consistency:** drops by 3.7–14.8 points from high- to low-resource languages. English is the destination of 91.2% of annotated language switches. — [arXiv 2609.23490 HTML](https://arxiv.org/html/2609.23490)
- **Mitigation:** none on the model side. BabelFlow is a benchmark-translation pipeline. — [arXiv 2609.23490 HTML](https://arxiv.org/html/2609.23490)

### Inferences
- The English drift and the rising tool-use error share with lower resource level are supportive context for the proposed paper's motivation, but they come from frontier models.

### Gaps
- No missing-tool-call rate by language could be read, because the per-language error figures were not available as numbers.

**Verdict:** differentiates. It uses frontier models only, has no Urdu and no small models, reports no per-language no-call rate, and tests no English pivot. It is supportive background, not a novelty threat.

## Q3. MASSIVE-Agents (Kulkarni, Mazzia, Gaspers, Hench, FitzGerald; Findings of EMNLP 2025, pp. 20193–20215)

### Takeaway
MASSIVE-Agents includes ur-PK and hi-IN and two ≤4B models (Llama 3.2 1B and 3B), which collapse to near-zero accuracy. The authors attribute small-model failures mainly to "basic syntax errors", not to abstaining from calls. It has no "no function call" error category and no response-language condition. Its prompt-translation ablation shows that translating instructions and descriptions into Hindi hurts small models, which is evidence for keeping the interface in English, but it was not tested on Urdu.

### Cited Findings
- **Scale:** 52 languages, 47,020 samples (about 904 per language), 55 functions, 286 arguments. Single-turn, BFCL-format, greedy decoding. "Instructions and function descriptions are in English for both templates"; only the user query is in the target language. — [ACL Anthology 2025.findings-emnlp.1099](https://aclanthology.org/2025.findings-emnlp.1099.pdf)
- **Models (21, via Amazon Bedrock):** Llama 3.2 1B, Llama 3.2 3B, Llama 3.1 8B, Llama 3.2 11B, Mistral 7B, Mixtral 8x7B, Command R/R+, Llama 3.1 70B/405B, Claude 2.1 through 3.5 v2 Sonnet, and Nova Micro/Lite/Pro/Premier. "Non-thinking models" only, from 1B to 405B. — [ACL Anthology, Table 1](https://aclanthology.org/2025.findings-emnlp.1099.pdf)
- **Headline results:** "Some models, particularly smaller ones, yielded a score of zero for the more difficult languages." Llama scales "from 1B (AST: 0.23%, FSA: 2.50%) to 405B (AST: 25.61%, FSA: 81.07%)." Llama 3.2 3B averages 4.33 AST zero-shot and 3.91 one-shot. — [ACL Anthology §3.2, Table 2](https://aclanthology.org/2025.findings-emnlp.1099.pdf)
- **Per-language scores for ≤4B models**, extracted from appendix Tables 5–8 with columns mapped to per-table model headers (10k split):

  | Model | Metric | en-US | hi-IN | ur-PK |
  |---|---|---|---|---|
  | Llama 3.2 1B | AST, BFCL zero-shot (T5) | 0.00 | 0.54 | 0.53 |
  | Llama 3.2 1B | FSA, zero-shot (T6) | 3.68 | 3.24 | 3.16 |
  | Llama 3.2 1B | AST, custom one-shot (T7) | 2.10 | 0.00 | 0.00 |
  | Llama 3.2 1B | FSA, one-shot (T8) | 9.47 | 1.62 | 3.16 |
  | Llama 3.2 3B | AST, zero-shot (T5) | 18.42 | 4.87 | 6.32 |
  | Llama 3.2 3B | FSA, zero-shot (T6) | 54.21 | 30.81 | 28.42 |
  | Llama 3.2 3B | AST, one-shot (T7) | 14.21 | 5.95 | 2.63 |
  | Llama 3.2 3B | FSA, one-shot (T8) | 48.95 | 30.27 | 42.63 |

  For contrast, Nova Premier zero-shot AST is en 57.37, hi 57.34, ur 38.42. Claude 3.5 Sonnet's lowest language on the full split is ur-PK (19.36). — [ACL Anthology, App. Tables 3, 5–8](https://aclanthology.org/2025.findings-emnlp.1099.pdf)
- **Error analysis (Fig. 3):** categories are Invalid value for parameter, Wrong function, Missing required parameter, Invalid syntax, Unexpected parameter, Wrong number of functions, and Correct. There is no explicit "no function call" or "text-only answer" category; a plain-text reply would fall under "Invalid syntax". In the authors' words, "Small models like Llama 3.2 1B primarily fail due to basic syntax errors, reflecting their fundamental struggle with function call structure and with instruction following due to the size of the context" (prompts exceed 12,000 tokens). Error breakdown by language is not given. — [ACL Anthology §3.2](https://aclanthology.org/2025.findings-emnlp.1099.pdf)
- **Translation ablation:** run on 7 models with it, de, es, ja, **hi** and zh, not Urdu. Instructions and/or descriptions were translated with Amazon Translate. "Smaller models like Llama 3.1 8B show significant performance degradation when moving away from English instructions." For Llama 3.1 8B, the fully Hindi-translated prompt changes AST by −26 (en test), −70 (de), −61 (hi test), and so on. Larger models gain from translated descriptions only. There is no query-to-English pivot condition. — [ACL Anthology §3.3, Fig. 4](https://aclanthology.org/2025.findings-emnlp.1099.pdf)

### Inferences
- The proposed paper's Urdu and Hindi collapse for ≤4B models is consistent with MASSIVE-Agents' numbers: Llama 3.2 3B zero-shot AST of 18.42 for English vs 4.87 for Hindi and 6.32 for Urdu. But MASSIVE-Agents attributes the failure to syntax and context length and never isolates "answered in prose without calling".
- Its single-turn voice-assistant setting, with every query requiring a call and no system instruction about answer language, means it cannot test either the response-language trigger or pivot recovery.

### Gaps
- The share of small-model "Invalid syntax" outputs that are actually prose answers is not reported.
- There is no Gemma, Qwen or Phi small model, and no Roman Urdu.

**Verdict:** partially overlaps. It shows small models (1B/3B) near zero on ur-PK and hi-IN with English tool definitions, but frames the cause as syntax and context failure. It has no no-call metric, no response-language condition and no English-pivot recovery.

## Q4. Nawal, Baser, Gurusamy (NUS), arXiv 2610.23093, "Disentangling Language Effects on Tool Admission and Post-Retrieval Safety"

### Takeaway
This is counter-evidence for a naive version of the claim. In a URL-retrieval setup, open 3–14B models (including two 3B models) call the tool on about 94–97% of benign requests in Hindi, Igbo and Swahili, almost the same as in English. The paper does separate request language from answer language, but only studies how answer language affects harmfulness.

### Cited Findings
- **Models (10):**
  - Open 3–14B: Qwen-2.5-3B, Llama-3.2-3B, Llama-3.1-8B, Qwen-2.5-14B.
  - Open 27–31B: Qwen-3.5-27B, Gemma-4-31B.
  - Closed: claude-haiku-4-5, gemini-2.5-flash, claude-sonnet-4, gpt-4.1.
  - Supplementary: Qwen-2.5-7B, Mistral-Nemo-12B, o4-mini.

  Languages are en, zh, Hindi, Igbo, Swahili, Lao and Haitian Creole. There is no Urdu or Roman Urdu. 296 harmful behaviours. — [arXiv 2610.23093](https://arxiv.org/html/2610.23093)
- **Benign call rates, Open 3–14B group average (Table 24, App. D.3):** en 97.2, zh 96.0, **hi 96.2**, ig 93.7, sw 93.8. Closed-weight group: en 95.5, zh 96.1, hi 94.7, ig 95.3, sw 96.0. There is no per-model benign breakdown, and Lao and Haitian Creole are omitted. — [arXiv 2610.23093 App. D.3](https://arxiv.org/html/2610.23093)
- **Harmful-request admission rises** in non-English (mean 46.9% en to 67.4% non-English). For the 3–14B group: en 61.7, hi 83.1, ig 92.2. — [arXiv 2610.23093](https://arxiv.org/html/2610.23093)
- **No-call branch for small models:** few no-call responses remain because small models "call the tool in nearly every request". Among them (Lao/Haitian Creole, 3–14B), refusal is 65.5%/54.1% and language deflection 8.0%/6.8%. For Qwen-2.5-3B, refusal is 22.2%/20.0%. — [arXiv 2610.23093 App.](https://arxiv.org/html/2610.23093)
- **Interface:** the system prompt and tool description are in English by default. Localising them raises harmful admission in closed models (e.g. Hindi 26.7 to 37.9). — [arXiv 2610.23093 App. A.2, E.3](https://arxiv.org/html/2610.23093)
- **English pivot (App. E.6, closed models, harmful requests):** translating the request to English before the tool decision gives admission of 45.6 (zh), 42.1 (hi), 50.0 (ig) and 42.7 (sw), vs 39.1 for native English. The gap persists. — [arXiv 2610.23093 App. E.6](https://arxiv.org/html/2610.23093)
- **Query vs response language:** separated. Request language drives admission; a directive to answer in the page's language raises harmfulness after retrieval in closed models (mainly zh and hi). — [arXiv 2610.23093](https://arxiv.org/html/2610.23093)

### Inferences
- In a single-tool, URL-in-prompt setting, which gives an obvious retrieval cue, small models do not abstain in Hindi. The proposed paper must explain the difference. Likely factors are multi-tool or optional-tool settings, no explicit URL, multi-turn chat, an Urdu or Roman Urdu script, a response-language instruction, or Gemma 4 E2B specifics. Reviewers may cite this paper against a broad claim.

### Gaps
- Per-model benign rates for Qwen-2.5-3B and Llama-3.2-3B are not published; only group means exist.
- Answer-language effects on benign tool admission are not reported.

**Verdict:** differentiates. In its setup, small models keep calling tools on benign Hindi requests (~96%), and the language effect it reports is increased admission of harmful requests. This bounds the proposed claim and should be addressed explicitly.

## Q5. Santillana, arXiv 2610.02142, "Keyword Harnesses Fail Open: A Cheap Diagnostic Ladder for Tool-Use Claims in Small Language Models"

### Takeaway
This paper does show a small model's tool-call-start-token probability collapsing (about 1e-4 to 1e-5), but it attributes the collapse to pretraining composition, not to language or prompt templates, and it uses only Spanish/LATAM security models.

### Cited Findings
- **Models:** VectraYX-600M (661.6M) and VectraYX-1B (1,109M), Spanish/LATAM security models sharing a tokenizer and chat template. — [arXiv 2610.02142](https://arxiv.org/html/2610.02142)
- **Start-token probability:** the 1B assigns roughly 10⁻⁴ to 10⁻⁵ to `<|tool_call|>` at the start of the assistant turn, while the 600M emits it greedily. Probes across checkpoints suggest "web-heavy" training erased an earlier prior. — [arXiv 2610.02142](https://arxiv.org/html/2610.02142)
- **Attribution:** pretraining or "bootstrap composition", not scale, language or template. A section heading reads "Register, not language, is the surface variable that bites." — [arXiv 2610.02142](https://arxiv.org/html/2610.02142)
- **Fix:** targeted SFT (diverse corpus, 5× learning rate, about 2,202 steps). Well-formed emission rises from 0.100 to 0.959. No pivot or template intervention is tested. — [arXiv 2610.02142](https://arxiv.org/html/2610.02142)

### Inferences
- This paper offers a reusable diagnostic: measuring P(tool-call start token) at the first assistant position is a clean mechanistic probe for the proposed paper (e.g. Urdu vs English for Gemma 4 E2B). It is a method to borrow and cite, not a prior result.

### Gaps
- The second half of the HTML (appendices) was not read, so a minor language analysis there cannot be ruled out. The abstract and headings suggest there is none.

**Verdict:** differentiates. It shows a start-token collapse, but in Spanish security models, caused by pretraining, with no cross-language comparison and no attribution to templates. Its probe method is useful to adopt.

## Overall ranking of threat

1. **Mukherjee et al. 2608.11110 (strongest).** It already has the sentence "fails to act at all … on low-resource Indic languages" and covers Urdu, Hindi and Gemma-3-4B, but in a frontier model under forced-tool, English-scaffold, symbolic tools, with no answer-language condition.
2. **MASSIVE-Agents.** Small models fail on ur-PK and hi-IN, but this is framed as syntax and context failure, with no no-call metric and no pivot.
3. **Nawal et al.** It is a counter-example rather than a threat: small models keep calling tools on benign Hindi requests in a URL-retrieval task.

BabelArena (frontier only, no Urdu) and Santillana (no language effect) do not threaten novelty.

Defensible novelty for the proposed paper:
- ≤4B on-device models, including Gemma 4 E2B, which none of these papers test.
- Per-language rate of complete tool abstention (plain-text answer) under optional (auto) tool choice.
- Urdu, Roman Urdu and Hindi, especially Roman Urdu, which none include.
- Separating request language from an answer-in-language instruction.
- An end-to-end English pivot that restores the tool-call rate.
