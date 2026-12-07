# Multilingual and cross-lingual function calling, with a focus on tool abstention / the decision WHETHER to call a tool

Scope note: research done 7 Dec 2026 with web search and arXiv abstract/HTML fetches. "Full text (HTML)" means I read the arXiv HTML through a summarising fetch tool. That reading is reliable for headline numbers and tables named in the text, but it can miss figure-only numbers. "Abstract only" means I read only the abstract page. The MASSIVE-Agents PDF could not be parsed; its facts come from search snippets and the ACL Anthology listing.

**NOVELTY-THREAT SUMMARY (read first):** I found NO paper that reports the specific finding: small (≤4B) on-device instruction-tuned models stop emitting tool calls and answer from memory when the conversation is in a lower-resource language (Urdu / Roman Urdu / Hindi), or when told to answer in that language, with English-tools-then-translate recovering the behaviour. The closest partial overlaps:
1. **Ersoy et al. 2025 (arXiv 2509.20957).** Arabic, 7–9B models. Reports a "should have invoked a tool but didn't" signal as function-call recall, and recall is lower in Arabic than in English (e.g. 0.25 vs 0.44 on one tool). This is the closest prior report of under-calling in a non-English language. Differences: Arabic not Urdu, 7–9B not ≤4B, fine-tuned Fanar models, framed as recall.
2. **Nawal et al. 2026 (arXiv 2610.23093).** Shows language changes the tool-admission decision, but in the OPPOSITE direction: non-English harmful requests get MORE retrieval-tool calls. It includes 3B models, Hindi, and a response-language directive.
3. **Luo et al. ACL 2026 "Lost in Execution" (2601.05366).** Tests Hindi, and tests pre-translation (PRE) and post-translation (POST) mitigations. It has NO no-call category, and its dominant error is arguments written in the wrong language.
4. **Mukherjee, Bali, Sitaram COLM 2026 (2608.11110).** Finds that cross-lingual "action policy" retention breaks down below about 10B parameters and that agents pivot through English. It does not report tool-call rates.

---

## Q1. Multilingual function-calling benchmarks and analyses: languages, model sizes, what is translated, error taxonomy, no-call category

### Takeaway
Since 2025 a dense cluster of BFCL-derived multilingual benchmarks has appeared: MASSIVE-Agents (52 languages), MLCL (zh/hi/ig), BFCL-Hi, an Arabic BFCL, Multilingual-BFCL (vi/th), ITC, mAPICall-Bank, BabelArena, τ-bench-LILT and MAPS. Almost all translate only the user query and keep the tools in English. Almost all score with AST accuracy. None reports a per-language "no tool call emitted" rate as a headline metric. The field's dominant reported failure mode is argument/parameter language mismatch, not abstention. Urdu and Roman Urdu are essentially absent; the only exception may be MASSIVE-Agents, which inherits MASSIVE's locales (unverified).

### Cited Findings

**Lost in Execution / MLCL.** Luo, Kutralingam, Okoani, Xu, Wei, Hu, "Lost in Execution: On the Multilingual Robustness of Tool Calling in Large Language Models," ACL 2026 (arXiv 2601.05366; Anthology 2026.acl-long.2039). Read: full text (HTML v2).
- Languages: Chinese, Hindi, Igbo, against English. — [arXiv](https://arxiv.org/abs/2601.05366)
- Models: GPT-5, GPT-5 mini, GPT-5 nano; DeepSeek V3.2; Llama 3.1 8B and 70B; Qwen3 8B, 14B, 30B-A3B, 32B and Next-80B-A3B; Granite 4 h-tiny and h-small. No model is clearly ≤4B dense; Granite h-tiny and the GPT-5 nano size are unstated. — [arXiv HTML](https://arxiv.org/html/2601.05366v2)
- What is translated: ONLY the user query. Function names, parameter keys and tool descriptions stay in English. — [arXiv HTML](https://arxiv.org/html/2601.05366v2)
- Taxonomy: syntax errors; function-level errors (wrong function name, missing parameters); parameter-value language mismatch (subtypes: wrong value, relevant but incorrect, same meaning); and parameter-value errors without language mismatch. Language mismatch is the "dominant failure mode", and many failures occur even when intent understanding and tool selection are correct. — [arXiv](https://arxiv.org/abs/2601.05366); [HTML](https://arxiv.org/html/2601.05366v2)
- **No "no function call / abstention" error category is defined.** The system prompt tells models to point out when no function applies, but the paper reports no rate for this. — [arXiv HTML](https://arxiv.org/html/2601.05366v2)
- Mitigations: PT (translated prompt plus an instruction to output values in English; compliance is inconsistent), PRE (the same model translates the query to English first; generally the most effective) and POST (translate the argument values to English before execution). All three reduce mismatch, none reaches English level, and in Igbo they can increase errors. — [arXiv HTML](https://arxiv.org/html/2601.05366v2)
- Relation to our claim: it **differentiates** us, and it is the most important paper to position against. It shows non-English queries break calls at the argument level, while our claim is that calls are not emitted at all. Its PRE mitigation closely resembles our "tools in English then translate" recovery, so we must cite it as prior art for the mitigation.

**MASSIVE-Agents.** Kulkarni, Mazzia, Gaspers, Hench, FitzGerald, "MASSIVE-Agents: A Benchmark for Multilingual Function-Calling in 52 Languages," Findings of EMNLP 2025 (2025.findings-emnlp.1099). Read: search snippets and Anthology listing only; the PDF was not parseable.
- 52 languages, built by reformatting MASSIVE (an SLU dataset) into the BFCL format. It has 47,020 samples, about 904 per language, 55 functions and 286 arguments. — [Anthology](https://preview.aclanthology.org/dashboard/2025.findings-emnlp.1099); [Amazon Science PDF](https://assets.amazon.science/91/54/8aa885d04ccbb58f9b16da17f632/scipub-approval152129-35517880-massiveagents-a-benchmark-for-multilingual-functioncalling-in-52-languages.pdf)
- The best model, Nova Premier, averaged 34.05% AST accuracy across languages, ranging from 57.37% in English to 6.81% in Amharic. Amharic and Javanese are consistently lowest. It includes ablations with a 1-shot prompt and with prompts translated into different languages. — [Anthology](https://preview.aclanthology.org/dashboard/2025.findings-emnlp.1099)
- Relation: **differentiates or supports.** It is the largest language sweep, but it measures AST accuracy, and I could not verify whether it separates out "no call" outputs. It probably contains Urdu and Hindi, because MASSIVE's locales include ur-PK and hi-IN (my background knowledge, unverified here). Its per-language Urdu and Hindi numbers would make a useful baseline.

**BFCL-Hi.** Kamath, Singla, Paul, Joshi, Vaidya, Chauhan, Wartikar, "Benchmarking Hindi LLMs: A New Suite of Datasets and a Comparative Analysis," arXiv 2508.19831 (NVIDIA). Read: full text (HTML v2).
- Built from BFCL V2 with 2,251 samples. Conversation histories were translated with Google Cloud Translation, with no reported human verification. Function names, descriptions and parameters stay in English. Categories: simple, multiple, parallel, relevance and irrelevance. — [arXiv HTML](https://arxiv.org/html/2508.19831v2)
- Includes ≤4B models: Nemotron-4-Mini-Hindi-4B 52.82; Llama-3.2-3B 33.81; Gemma-2-2b-it 32.96. Larger models: Gemma-3-27b-it 62.42; GPT-OSS-120B (medium reasoning) 66.19. — [arXiv HTML](https://arxiv.org/html/2508.19831v2)
- No separate relevance or irrelevance numbers, no English baseline, and no analysis of non-calls. — [arXiv HTML](https://arxiv.org/html/2508.19831v2)
- Relation: **supports** our claim that small models are weak in Hindi tool use, and it is a ready Hindi test set. It does not threaten novelty. The fact that a Hindi-adapted 4B beat 2–3B general models hints that language-targeted SFT helps.

**Arabic BFCL.** Kubrak, El-Moselhy, Alsulami, Altuwaim, Ismail Fawaz, Alsaby, "Arabic Prompts with English Tools: A Benchmark," LLMs4All Workshop @ IEEE BigData 2025 (arXiv 2601.05101). Read: full text (HTML).
- Machine-translated BFCL with minimal human review. A 2×2×2×2 factorial design crosses system-prompt language, invocation style (native vs prompt-based), query language and tool-description language over 14 BFCL categories, including Irrelevance and Relevance. — [arXiv HTML](https://arxiv.org/html/2601.05101)
- Models: gpt-oss-20b, Llama-3.3-70B, Qwen3-30B, **Qwen3-4B (instruct and thinking)**. — [arXiv HTML](https://arxiv.org/html/2601.05101)
- Results:
  - Average tool-calling accuracy drops 5–10% with Arabic queries.
  - Some tasks fall from 80–90% to 40–60%.
  - Qwen3-4B peaks at 100% in English and 82% in Arabic.
  - Relevance and Simple show the smallest drops.
  - Arabic tools plus Arabic queries is worse than Arabic queries with English tools (a "compounding" penalty).
  - The thinking variant of Qwen3-4B clearly beats the instruct variant, especially in Arabic.
  - Native vs prompt-based invocation is not significant (p≈0.118).
  - Source: [arXiv HTML](https://arxiv.org/html/2601.05101)
- **No tool-call-rate or no-call metric is reported.** — [arXiv HTML](https://arxiv.org/html/2601.05101)
- Relation: **supports** keeping tools in English, and it includes a ≤4B model. It does not report abstention.

**Arabic tool-calling SFT.** Ersoy, Altinisik, Sencar, Darwish (QCRI), "Tool Calling for Arabic LLMs: Data Strategies and Instruction Tuning," arXiv 2509.20957 (Sep 2025). Read: full text (HTML). **FLAG: this paper reports under-calling in the non-English setting.**
- Models: Fanar-1-9B base and instruct; Qwen2.5-7B-Instruct. — [arXiv HTML](https://arxiv.org/html/2509.20957)
- It measures "the LLM should have invoked a tool but didn't" via function-call recall. Arabic vs English, Exp. 1 / Exp. 2:
  - CustomTools: 0.66 vs 0.70 / 0.82 vs 0.80.
  - IslamicRAGTool: **0.25 vs 0.44** / 0.47 vs 0.58.
  - Source: [arXiv HTML](https://arxiv.org/html/2509.20957)
- Irrelevance (no-call) recall on CustomTools, Arabic / English:
  - Exp. 1: 0.97 / 0.98.
  - Exp. 3: 0.74 / 0.87. General SFT biased the model toward calling.
  - Exp. 4: 0.89 / 0.94. Adding Arabic data partly recovered it.
  - Exp. 5: 1.00 / 1.00.
  - Source: [arXiv HTML](https://arxiv.org/html/2509.20957)
- Argument-error taxonomy: Paraphrasing Variance 50.2%; Translation Discrepancy 38.2% overall and 53.1% of Arabic errors; Wrong Argument Values 6.8%; Incomplete Context 4.8%. — [arXiv HTML](https://arxiv.org/html/2509.20957)
- Mitigations: bilingual SFT raised CustomTools Arabic argument accuracy from 0.58 to 0.80. Tool-specific SFT reached 0.99–1.00. — [arXiv HTML](https://arxiv.org/html/2509.20957)
- Relation: **partial novelty threat, the closest one found.** It shows lower tool-invocation recall in Arabic for 7–9B fine-tuned models. It does not study ≤4B off-the-shelf on-device models, response-language instructions, or Urdu/Hindi, and it does not frame the result as the model answering from memory. We must cite it and distinguish ourselves from it.

**AISA-AR-FunctionCall.** Nacar et al. (25 authors), "From Language to Action in Arabic: Reliable Structured Tool Calling via Data-Centric Fine-Tuning," arXiv 2603.16901 (Mar 2026). Read: abstract only.
- It fine-tunes **FunctionGemma 270M** and reports "severe structural instability" in Arabic.
  - Parse failures fall from 87% to below 1%.
  - Function-name accuracy improves more than 8×.
  - Errors shift from structural collapse to semantic misalignment.
  - A reasoning-augmented LoRA variant is also tested.
  - Source: [arXiv](https://arxiv.org/abs/2603.16901)
- Relation: **supports.** A Gemma-family on-device tool model fails in a non-English language, and data-centric SFT fixes it. It is unclear whether "parse failures" include plain-text answers in place of calls; check the full text.

**Multilingual-BFCL (vi/th).** Qualgo Technologies, Hugging Face dataset (gated).
- BFCL-VN and BFCL-TH, with 3,641 non-multi-turn samples each. Targets about 1B multilingual models. — [HF](https://huggingface.co/datasets/qualgo-technologies/Multilingual-BFCL)
- Relation: a small-model multilingual BFCL, but there is no paper with findings I could access.

**ITC.** Zhang & Zhu, "Enhancing Tool Calling in LLMs with the International Tool Calling Dataset," arXiv 2603.05515. Read: abstract only.
- 3,571 real APIs and 17,540 tasks across 20 categories and 40 countries. Fine-tuning on ITC yields "significant improvements, particularly for non-English queries." — [arXiv](https://arxiv.org/abs/2603.05515)
- Relation: a candidate source of multilingual SFT data for mitigation.

**mAPICall-Bank, Korean FunctionChat-Bench, MediaTek Traditional Chinese, ACEBench, BenchMAX.**
- mAPICall-Bank covers 11 languages including ja and zh, with a translation pipeline that uses LLMs. MediaTek's work improves Traditional Chinese function calling. — [arXiv 2412.01130](https://arxiv.org/html/2412.01130v2)
- Kanana built a Korean function-calling corpus by translation and introduced FunctionChat-Bench. — [arXiv 2502.18934](https://arxiv.org/pdf/2502.18934)
- ACEBench is English/Chinese. BenchMAX has a translated tool-use track. — per search summary, [arXiv 2603.05515 context](https://arxiv.org/html/2603.05515v1)
- I did not verify per-paper numbers.

**BabelArena.** Kuang et al., "BabelArena: A Large-Scale Multilingual Benchmark for LLM Agents," arXiv 2609.23490 (Sep–Nov 2026). Read: abstract only.
- 23 languages and 702 tasks giving 16,146 instances, with five frontier models. — [arXiv](https://arxiv.org/abs/2609.23490)
- Findings:
  - Lower-resource languages show a larger share of tool-use and control-flow failures.
  - They use up to about 2× the input tokens.
  - Language consistency drops on structured-output tasks, with switches overwhelmingly toward English.
  - Source: [arXiv](https://arxiv.org/abs/2609.23490)
- Relation: **supports** the claim that tool-use failure grows in low-resource languages. It covers frontier models only, and no call rates are given in the abstract.

**τ-bench-LILT.** Uhlig, Mokhtari, Arslan, Kim, Wuebker, arXiv 2611.07203 (Nov 2026). Read: full text (HTML).
- Setup: de, ko, tr and fa, compared with English. Only the user simulator, databases and tasks are localized; the agent prompt, policies and tools stay in English. All eight models are frontier models. — [arXiv HTML](https://arxiv.org/html/2611.07203v1)
- Pass^4 drops by up to about 61 points; for example, Nemotron 3 Ultra retail scores 78.1 in English and 17.5 in Farsi. — [arXiv HTML](https://arxiv.org/html/2611.07203v1)
- **Agents ask fewer clarifying questions in Turkish and Farsi.** For example, GPT-5.6 Sol asks in 24.1% of English trials vs 9.6% of Farsi trials. — [arXiv HTML](https://arxiv.org/html/2611.07203v1)
- Tool-call counts and missing calls are not quantified. — [arXiv HTML](https://arxiv.org/html/2611.07203v1)
- Relation: **supports by analogy.** Agents take fewer interactive actions in lower-resource languages, and "act less in language X" is the same shape as our claim.

**OmnilingualGAIA2.** arXiv 2608.08775. Read: search snippet only.
- Only GPT-5.4 systematically issues MORE tool calls off-English, about 21.6% more, largest in Hindi and Spanish. Off-English, agents spend more of their tool budget on exploratory reads and less on writes. Tool volume and success move independently. — [arXiv HTML](https://arxiv.org/html/2608.08775)
- Relation: **counter-evidence at frontier scale.** Frontier models do not under-call off-English, which strengthens the argument that the effect is specific to small models.

**MAPS.** Hofman et al., "MAPS: A Multilingual Benchmark for Agent Performance and Security," arXiv 2505.15935; Findings of EACL 2026. Read: search snippets.
- Covers GAIA, SWE-Bench, MATH and ASB in 11 languages (no Urdu or Hindi), with 805 tasks. Performance and security degrade from English, and the degradation correlates with the amount of translated input. — [arXiv](https://arxiv.org/html/2505.15935v3); [Anthology](https://aclanthology.org/2026.findings-eacl.42)

**LoWAgent.** arXiv 2610.27205. Read: snippet only.
- A web-agent benchmark localized into en, bn, hi, **ur** and am. It tests whether post-training helps. — [arXiv](https://arxiv.org/pdf/2610.27205)
- Relation: the only agent benchmark found that includes Urdu. It covers web agents, not function calling, and I did not read its findings.

**Ticket-Bench.** arXiv 2509.14477, "A Kickoff for Multilingual and Regionalized Agent Evaluation." Not read. — [arXiv](https://arxiv.org/pdf/2509.14477)

**M-SQE.** arXiv 2609.18445, "Multilingual Skill Quality Estimation for Enhancing Language Equality in Agentic Skill Use." Not read. — [arXiv](https://arxiv.org/pdf/2609.18445)

### Inferences
- Across benchmarks, the convention is to translate the query and keep tools in English, then score by AST match. Under AST scoring, a plain-text answer in place of a call is just "wrong". This likely hides abstention inside generic accuracy drops, which would explain why no paper names it. Our contribution can be framed as decomposing the multilingual accuracy drop into (a) no call emitted, (b) wrong-language arguments (Luo et al.), and (c) structural or parse failure (Nacar et al.).
- Evidence on ≤4B models is thin: BFCL-Hi (Gemma-2-2B, Llama-3.2-3B, Nemotron-4B), Arabic BFCL (Qwen3-4B), AISA (FunctionGemma 270M) and When2Call (English only). Gemma 3n / Gemma 4 E2B-class on-device models appear in none of them.
- Urdu and Roman Urdu are absent from all function-calling benchmarks I found, except possibly MASSIVE-Agents through ur-PK. Romanized and code-switched tool use is entirely unstudied (see Q3).

### Gaps
- I could not read the MASSIVE-Agents full text. Its Urdu/Hindi scores, the small models it tests, and whether it counts non-call outputs are unverified.
- The MLCL per-language error percentages are only in Figure 4, so I did not get them.
- The full texts of BabelArena, ITC, OmnilingualGAIA2, LoWAgent, Ticket-Bench and M-SQE were not read. Any of them could contain a per-language "no tool call" statistic. **I recommend checking BabelArena's "tool-use failure" breakdown and LoWAgent's Urdu results specifically.**
- English is Not All You Need (arXiv 2604.13286; Dhaliwal et al.; abstract only) studies multilingual SFT mixtures for math and API calling, with models up to 8B and 220 SFT runs. It finds that adding even one non-English language helps English and cross-lingual transfer, but gains stay limited for distant low-resource languages ([arXiv](https://arxiv.org/abs/2604.13286)). I could not get its language list, its sizes, or whether it reports no-call errors.

---

## Q2. Work on the tool-invocation decision itself (when to call, abstention, over- and under-calling), and whether any of it varies language

### Takeaway
The "when to call" literature is large and growing fast in 2025–2026: When2Call, When2Tool, over-calling-bias papers, a necessity/utility framework, BFCL irrelevance, and RL-induced abstention loss at 1–2B. It is **essentially all English**. When2Call explicitly lists multilingual as future work. The only work that varies language on the admission decision (Nawal et al. 2026) finds increased calling for non-English harmful requests. The only report of decreased calling for benign non-English requests is the recall gap in Ersoy et al. (Arabic, 7–9B, see Q1). No when-to-call study has done this for ≤4B models or for Urdu/Hindi.

### Cited Findings
- **When2Call.** Ross, Mahabaleshwarkar, Suhara (Harvard/NVIDIA), "When2Call: When (not) to Call Tools," NAACL 2025 (2025.naacl-long.174; arXiv 2504.18851). Read: full text (HTML).
  - Four answer categories: direct answer (counted as hallucination), tool call, follow-up question, unable to answer. — [arXiv HTML](https://arxiv.org/html/2504.18851v1); [Anthology](https://aclanthology.org/2025.naacl-long.174)
  - Small models evaluated: Llama-3.2 1B/3B, Qwen2.5 0.5B–3B, xLAM-1B, Minitron-4B.
  - Tool-hallucination rate with no tools provided: Llama-3.1-8B 67%, Llama-3.2-3B 52%, Llama-3.2-1B 43%, Qwen2.5-7B 21%, GPT-4o 26%, Minitron-4B-RPO 1.9%. — [arXiv HTML](https://arxiv.org/html/2504.18851v1)
  - Adding When2Call to SFT made the 4B model over-conservative: BFCL Live AST fell 6.2%. RPO training mitigates this; the 8B RPO reaches F1 52.4 and 78.1% on BFCL Irrelevance. — [arXiv HTML](https://arxiv.org/html/2504.18851v1)
  - **It is English-only and names multilingual tool calling as future work.** — [arXiv HTML](https://arxiv.org/html/2504.18851v1)
  - Relation: **the key methodological anchor.** Our paper is effectively "When2Call across languages for on-device models", and the gap When2Call explicitly names is ours. Note the direction: When2Call's main concern is over-calling or hallucinated calls, while ours is under-calling.
- **When2Tool.** "LLM Agents Already Know When to Call Tools — Even Without Reasoning," arXiv 2605.09252. Read: snippet.
  - 18 environments. Tool necessity is linearly decodable from pre-generation hidden states (AUROC 0.89–0.96), and the probe beats verbalized reasoning. Probe&Prefill cuts tool calls by 48% at a 1.7% accuracy cost. — [arXiv](https://arxiv.org/html/2605.09252v2); [project](https://lilywenglab.github.io/when2tool/)
  - Relation: a probing method we can reuse. We can test whether the "need a tool" representation persists in Urdu while the call itself is not emitted, i.e. a knows-but-doesn't-call dissociation. That would be a strong mechanistic contribution.
- **"To Call or Not to Call: Diagnosing Intrinsic Over-Calling Bias in LLM Agents,"** arXiv 2605.18882. Read: snippet.
  - Frames over-calling as an intrinsic call offset in the decision mapping. Notes that on When2Call, models do much better on queries that need a tool than on queries where not calling is correct. — [arXiv](https://arxiv.org/pdf/2605.18882)
- **"To Call or Not to Call: A Framework to Assess and Optimize LLM Tool Calling,"** arXiv 2605.00737. Read: snippet.
  - Defines "True Need" as the difference between no-tool and always-tool performance. LLMs often misjudge need. — [arXiv HTML](https://arxiv.org/html/2605.00737v1)
- **Tang et al., "Small Models Learn to Call, and Stop Declining: Abstention Loss in Tool-Use RL at 1–2B,"** NeurIPS 2026 SLM-Agents workshop. Read: abstract page.
  - Tool-use RL at 1–2B drops BFCL irrelevance detection by 26 and 32 points. Adding decline turns plus a light penalty on wrong calls preserves abstention; a reward for no-calls alone does nothing. Without the penalty, abstention ends at 13.8%. — [NeurIPS](https://neurips.cc/virtual/2026/171213)
  - **No multilingual aspect.** — [NeurIPS](https://neurips.cc/virtual/2026/171213)
  - Relation: it shows small-model tool decisions are fragile and training-shaped, but in the opposite direction (over-calling).
- **Nawal, Baser, Gurusamy, "Disentangling Language Effects on Tool Admission and Post-Retrieval Safety,"** arXiv 2610.23093 (Oct 2026). Read: full text HTML, first ~100k characters.
  - Setup: 10 models, including **Qwen2.5-3B, Llama-3.2-3B**, Qwen2.5-14B, Llama-3.1-8B, Qwen3.5-27B, **Gemma-4-31B**, claude-haiku-4.5, gemini-2.5-flash, claude-sonnet-4 and gpt-4.1. Seven languages: en, zh, **hi**, ig, sw, lo, ht. — [arXiv HTML](https://arxiv.org/html/2610.23093)
  - Admission design: the English system prompt and tool schema stay fixed, tool choice is auto, and only the request language varies. — [arXiv HTML](https://arxiv.org/html/2610.23093)
  - Harmful-request tool admission rises from 46.9% in English to 67.4% in non-English. For 3–14B models it is 61.7% in English, 75.6% in zh/hi and 92.1% in lower-resource languages. — [arXiv HTML](https://arxiv.org/html/2610.23093)
  - Benign admission stays at about 95% in English and Igbo for closed models. The benign–harmful gap narrows from 56.5 to 22.0 points, i.e. language reduces selectivity. — [arXiv HTML](https://arxiv.org/html/2610.23093)
  - It tests a response-language directive placed before tool choice. Reported effects are on harmfulness (50.3%→57.4%), not on admission rate. — [arXiv HTML](https://arxiv.org/html/2610.23093)
  - Relation: **the most important adjacent paper.** It already shows that request language shifts the call/no-call decision, including for 3B models and in Hindi, and that response-language directives matter. Its direction is MORE calling for harmful requests, with near-ceiling benign calling for closed models. It does not report small-model benign admission by language in the part I read. We must cite it as prior evidence that language moves tool admission, and position our under-calling on benign, tool-requiring queries as a distinct and opposite-sign phenomenon. Reconciling the two, e.g. "language erodes selectivity in both directions", could be a discussion point.
- **Santillana, "Keyword Harnesses Fail Open: A Cheap Diagnostic Ladder for Tool-Use Claims in Small Language Models,"** arXiv 2610.02142. Read: abstract only.
  - Two Spanish security small models, 600M and 1B. Lenient keyword metrics credit tool use the models never perform: the 1B emits valid calls on 0/6 verbatim training examples, and its first-token probability on `<|tool_call|>` is about 10⁻⁴–10⁻⁵. Targeted SFT restores valid emission from 0.100 to 0.959. — [arXiv](https://arxiv.org/abs/2610.02142)
  - Relation: **methodological warning and support.** A small model can lose the prior to emit the tool-call token entirely, which is a plausible mechanism for our 0/30. Its strict-diagnostic ladder is something reviewers will expect us to meet. A search summary claimed the paper argues apparent language effects are "template/register" artifacts, but **the abstract does not confirm this**; treat it as unverified and check the full text, because if true it is a confound we must control.
- Practitioner evidence (blog, not peer-reviewed): Qwen3-8B called tools on 38.2% of self-solvable queries and under-called on 3.5% of queries that needed tools. — [Medium](https://medium.com/@michael.hannecke/your-local-agent-knows-when-it-needs-a-tool-whether-it-calls-one-is-a-different-question-a2dae65ef84e)
- "Tool Calling is Linearly Readable and Steerable in Language Models," arXiv 2605.07990. Read: snippet.
  - Smaller models such as Qwen 0.6B and base models get worse with longer prompts. — [arXiv HTML](https://arxiv.org/html/2605.07990v1)
  - Relation: a candidate mechanism and a steering mitigation, e.g. steering toward the call direction in Urdu.

### Inferences
- The literature consensus is that the main problem is over-calling or tool hallucination (When2Call, the over-calling-bias papers, abstention loss under RL). Our finding of under-calling in low-resource languages runs against that grain, which is a selling point. It also predicts a trade-off: interventions that make small models call more in Urdu may harm irrelevance detection. We should report both sides, e.g. BFCL irrelevance or When2Call in Urdu.
- Combining When2Tool-style probing with our language manipulation could separate "doesn't recognise tool need in Urdu" from "recognises it but the generation mode shifts to direct answering." The second interpretation fits the observation that "answer in Urdu" triggers the failure.

### Gaps
- MetaTool (Huang et al., ICLR 2024, arXiv 2310.03128; tool-usage awareness) and ToolBeHonest (arXiv 2406.20015; unsolvable tasks and tool hallucination) are foundational, but I did not re-verify them in this session. To my knowledge both are English-only.
- I found no multilingual version of When2Call, BFCL-irrelevance or MetaTool, apart from the irrelevance categories inside the Arabic BFCL and BFCL-Hi, which report no per-category numbers.

---

## Q3. Does prompt language, or an "answer in language X" instruction, change agentic, tool or structured-output behaviour (including code-switched and romanized input)?

### Takeaway
Yes, there is growing evidence that language changes agent behaviour beyond accuracy:
- Fewer clarifying questions (τ-bench-LILT).
- Altered tool admission (Nawal et al.).
- An English pivot in action plans, with policy retention collapsing below about 10B (Mukherjee et al.).
- Structured-output language consistency degrading toward English (BabelArena).
- Arguments copied in the user's language (Luo et al.).

No paper isolates an "answer in language X" instruction as the cause of tool non-emission, and there is no tool-use work on romanized or code-switched (Roman Urdu / Hinglish) input.

### Cited Findings
- **Mukherjee, Bali, Sitaram, "Actions Speak Louder than Words: Measuring Cross-Lingual Policy Retention in Tool-Using Agents,"** COLM 2026 (arXiv 2608.11110). Read: abstract only.
  - Setup: 8 models, 6 parallel benchmarks, 41 languages, 2.38M rollouts. — [arXiv](https://arxiv.org/abs/2608.11110)
  - Frontier models retain about 71–73% of their action policy across languages. **Retention breaks down below about 10B parameters.** — [arXiv](https://arxiv.org/abs/2608.11110)
  - Agents route non-English tasks through an English pivot, and this is causally important; models don't abandon it when instructed to. — [arXiv](https://arxiv.org/abs/2608.11110)
  - It warns that empty traces score perfectly under naive similarity, and that one trace-extraction regex produced a spurious multilingual failure: two worked examples raised accuracy 26×. — [arXiv](https://arxiv.org/abs/2608.11110)
  - Relation: **strong support and an important caveat.** Small-model action policies don't transfer across languages, which fits our claim. Its extraction-artifact warning means we must show our 0/30 is not a parser artifact: audit raw outputs for malformed or tag-variant calls, as Gemma 4 uses its own tool-call tokens. Need the full text to see whether "empty traces", i.e. no calls, are more frequent in low-resource languages for small models. **This is a potential novelty threat and its full text should be checked.**
- **BabelArena:** language consistency drops on structured-output tasks, switching toward English; lower-resource languages show more tool-use and control-flow failures. — [arXiv](https://arxiv.org/abs/2609.23490)
- **τ-bench-LILT:** fewer clarifying questions in tr/fa. Claude Opus 5 hallucinated user replies in 68.9% of Korean telecom trials and never in English. — [arXiv HTML](https://arxiv.org/html/2611.07203v1)
- **Nawal et al.:** a response-language directive raised pooled harmfulness from 50.3% to 57.4%. 3–14B models reply in English in only 3.5% (zh/hi) and 10.7% (ig/sw) of cases under the directive. — [arXiv HTML](https://arxiv.org/html/2610.23093)
- **Luo et al.:** models copy query-language tokens into arguments, which breaks execution. — [arXiv HTML](https://arxiv.org/html/2601.05366v2)
- **Arabic BFCL:** Arabic tool descriptions compound the Arabic-query penalty. — [arXiv HTML](https://arxiv.org/html/2601.05101)
- **Code-switched / romanized:** no tool-use benchmark found.
  - CodeMixBench covers Hinglish prompts, but for code generation. — [arXiv](https://arxiv.org/html/2505.05063v1)
  - COMI-LINGUA covers Hinglish NLP tasks, not tools. — [arXiv](https://arxiv.org/html/2503.21670v3)
  - Indi-RomCoM (arXiv 2606.30790) covers romanized Indic-English instructions; I could not confirm whether it includes tool use. — [arXiv](https://arxiv.org/pdf/2606.30790)

### Inferences
- The response-language instruction is our cleanest novel manipulation. Prior work varies the query language. Only Nawal et al. add a response-language directive, and they measure harm, not call rate. An ablation crossing query language × response-language instruction × tool-description language, as in the Arabic BFCL factorial, would make our finding much harder to dismiss.
- Roman Urdu / romanized input in function calling appears to be completely unstudied. That is a clear novelty point.

### Gaps
- I could not verify whether Mukherjee et al. report empty-trace (no-call) rates by language and model size. This is the highest-priority full-text check.
- I could not verify the claimed "register not language" confound in arXiv 2610.02142.

---

## Q4. Mitigations tested: translate-test, post-translation of arguments, multilingual tool SFT, constrained decoding / forced tool_choice

### Takeaway
Translate-test (PRE), post-translation (POST) and output-language instructions are tested in Luo et al. 2026. They help but don't reach English parity. Multilingual or bilingual SFT data is repeatedly shown to help (Ersoy et al., Nacar et al., ITC, English-is-Not-All-You-Need, Hindi-adapted Nemotron-4B). Decline/abstention training data is needed to avoid over-calling (When2Call, Tang et al.). **I found no paper testing constrained decoding or forced `tool_choice` as a multilingual mitigation.**

### Cited Findings
- PRE (translate query to English with the same model) is generally better than POST (translate argument values). Both reduce mismatch but neither reaches English level; they can hurt Igbo. — [Luo et al., arXiv HTML](https://arxiv.org/html/2601.05366v2)
- Keep tool descriptions in English: Arabic tools worsen Arabic-query accuracy. — [Kubrak et al., arXiv HTML](https://arxiv.org/html/2601.05101)
- Thinking mode helps small models in non-English: Qwen3-4B-thinking beats the instruct variant, especially in Arabic. — [Kubrak et al.](https://arxiv.org/html/2601.05101)
- Reasoning modes also raise BFCL-Hi scores; for example, GPT-OSS-20B goes from 54.60 to 64.77. — [BFCL-Hi](https://arxiv.org/html/2508.19831v2)
- Bilingual or tool-specific SFT:
  - Arabic argument accuracy 0.58→0.80; with tool-specific data, 0.99–1.00.
  - General English SFT reduced irrelevance recall (0.97→0.74 in Arabic), i.e. it biased the model toward calling.
  - Source: [Ersoy et al.](https://arxiv.org/html/2509.20957)
- Data-centric SFT of FunctionGemma 270M: Arabic parse failures fall from 87% to below 1%. — [Nacar et al.](https://arxiv.org/abs/2603.16901)
- ITC fine-tuning gives the largest gains on non-English queries. — [Zhang & Zhu](https://arxiv.org/abs/2603.05515)
- Multilingual SFT mixtures (math plus API calling, up to 8B) beat English-only, with limited gains for distant low-resource languages. — [Dhaliwal et al.](https://arxiv.org/abs/2604.13286)
- Abstention-preserving training needs decline examples plus a wrong-call penalty. — [Tang et al.](https://neurips.cc/virtual/2026/171213)
- When2Call-style RPO avoids the over-conservatism that SFT causes. — [When2Call](https://arxiv.org/html/2504.18851v1)
- Probe&Prefill steering cuts unnecessary calls by 48%. — [When2Tool](https://arxiv.org/html/2605.09252v2)
- Small-model tool-token emission can be restored by short targeted SFT (0.100→0.959 valid emission). — [Santillana](https://arxiv.org/abs/2610.02142)

### Inferences
- Our "tools in English, then translate" recovery is a variant of Luo et al.'s PRE/POST, so it is not novel as a mitigation per se. What is novel is applying it to recover call emission rather than argument correctness, and showing its cost/benefit on-device.
- The absence of constrained-decoding or forced-`tool_choice` baselines in the multilingual literature is an opening. Forcing a call should trivially restore emission, so the interesting measurement is whether forced calls in Urdu then carry correct, English-normalised arguments and how much irrelevance detection is lost. Probe-based steering, after When2Tool and 2605.07990, is a cheaper on-device alternative worth testing.

### Gaps
- No numbers were extracted for Luo et al.'s mitigation table (figure-only).
- I found no evaluation of xLAM/APIGen multilingual variants, Glaive multilingual, or Nexus multilingual data. Ersoy et al. translated Glaive and xLAM into Arabic: the Glaive-AR and xLAM-AR argument-accuracy results above come from that. — [Ersoy et al.](https://arxiv.org/html/2509.20957)
- I found no paper on Gemma 3n / Gemma 4 E2B tool calling in any non-English language.
