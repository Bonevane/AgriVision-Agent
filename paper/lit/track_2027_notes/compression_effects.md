# How LLM compression (quantization, pruning, distillation, vocabulary trimming) affects agentic/tool-use and multilingual/low-resource abilities

Scope note: these notes cover research for a proposed ACL/EMNLP 2027 paper. It asks (1) whether on-device compression makes small models' language-induced tool abstention in Urdu, Roman Urdu and Hindi worse, and (2) whether perplexity and KL miss tool-use loss. Research date: 7 Dec 2026.

**Verification levels.**
- "(abstract only)" means only the arXiv/ACL abstract page was read.
- "(full text partly read)" means the HTML full text was read in part.
- "(not re-fetched this session; from prior knowledge)" means the paper is well known, but its details were not re-verified here. Re-check exact numbers before citing.

**Headline flag.** No paper found studies compression × multilingual tool use / function calling. Searches for compressed models on non-English function calling found only the two halves separately (see Q1 and Q2 Gaps). The intersection appears open. This is the main differentiation claim, but it rests on searches, not exhaustive coverage.

---

## Q1. Compression vs agentic / tool-use capability

### Takeaway
ACBench (ICML 2025) is the canonical compression × agent benchmark. Its key results:
- 4-bit quantization costs only 1–3% on workflow and tool use but 10–15% on real-world agent tasks.
- Distilled models and small (≤3B) models are much more fragile.
- Everything is English-only, and nothing is measured on BFCL.

Later 2025–2026 evaluations (UniComp, ACE-Compression, the SLM pruning-vs-quantization study) agree on three points:
- Quantization retains more than pruning.
- Fine-grained, long-tail and instruction-following abilities degrade first.
- None measures tool-call *decisions* (call vs abstain) or multilingual tool use.

### Cited Findings

**ACBench.** Dong, Tang, Liu, Li, Chu, Li. "Can Compressed LLMs Truly Act? An Empirical Evaluation of Agentic Capabilities in LLM Compression." ICML 2025 (poster), arXiv:2505.19433 — [arXiv](https://arxiv.org/abs/2505.19433) (full text partly read: first ~100k of 178k chars) — [HTML](https://arxiv.org/html/2505.19433v2)
- Design: 12 tasks across 4 capabilities (workflow: WorfBench; tool use: T-Eval; long context: LongBench, LongGenBench, Needle-in-Haystack; real-world: AgentBoard). 15 models including Gemma-2B, Qwen2.5 1.5B–32B and DeepSeek-R1-Distill. Methods: GPTQ, AWQ, SmoothQuant, Wanda, SparseGPT (unstructured and 2:4). [arXiv](https://arxiv.org/abs/2505.19433)
- 4-bit quantization keeps workflow and tool use within 1–3% but drops real-world application accuracy by 10–15%. [arXiv](https://arxiv.org/abs/2505.19433)
- Tool use is T-Eval (plan, reason, retrieve, understand, instruct, review), not BFCL. DeepSeek-R1-Distill-Qwen2.5-7B tool-use average falls from ~70% to 43.6%. [HTML](https://arxiv.org/html/2505.19433v2)
- On Alfworld and Lumos workflow tasks, Qwen2.5-3B drops up to 50% under GPTQ and AWQ. Magnitude pruning degrades significantly. [HTML](https://arxiv.org/html/2505.19433v2)
- On AgentBoard, DeepSeek-R1-Distill-Qwen2.5-7B's PDDL progress rate falls from 33% to 1%. For 7B models, only AWQ and Wanda stay acceptable. [HTML](https://arxiv.org/html/2505.19433v2)
- Small models (Qwen2.5-1.5B/3B, MiniCPM-4B, Gemma-2B) have weak baselines and often fail basic tasks even uncompressed. Distilled models are consistently more compression-sensitive. [HTML](https://arxiv.org/html/2505.19433v2)
- The paper proposes ERank, Top-k ranking correlation and Energy as diagnostic metrics. It reports a strong Spearman correlation between perplexity and Top-k ranking, but does **not** correlate perplexity with agent-task performance. Its ERank-to-accuracy claim is not clearly supported by its own OPT table (2.7B has a lower ERank than 1.3B but higher accuracy). [HTML](https://arxiv.org/html/2505.19433v2)
- No multilingual evaluation. LongBench is bilingual (EN/ZH), but no per-language results are reported. [HTML](https://arxiv.org/html/2505.19433v2)
- Relation: **supports and differentiates.**
  - It establishes that "compression hurts agents unevenly" and that small and distilled models are fragile, which supports our premise.
  - It is English-only, has no BFCL, no call/abstain decision analysis, no structured width/depth pruning, and no vocabulary trimming.
  - Its own metric set (ERank, Energy, PPL) is never validated against tool decisions, which leaves room for our "metrics miss tool loss" claim.

**ACE-Compression.** Ning, Chen, Liang, Zhang, Fan. "ACE-Compression: An Ability-Centric Evaluation of Compressed Large Language Models." arXiv:2610.27913, 20 Oct 2026, preprint (abstract only) — [arXiv](https://arxiv.org/abs/2610.27913)
- Evaluates more than 35 compressed checkpoints from 6 open LLMs, quantized and pruned. Four abilities: procedural reasoning and constraint execution, knowledge grounding and truthfulness, social cognition, and persona/style fidelity. [arXiv](https://arxiv.org/abs/2610.27913)
- Compression "redistributes ability profiles": coarse and surface abilities persist, while fine-grained, long-tail and context-dependent abilities become fragile. Quantization consistently retains more than pruning. [arXiv](https://arxiv.org/abs/2610.27913)
- No tool-use or multilingual dimension appears in the abstract. [arXiv](https://arxiv.org/abs/2610.27913)
- Relation: **supports** (the "long-tail abilities break first" framing fits tool decisions in low-resource languages) and **differentiates** (no agentic or multilingual axis).

**UniComp.** von Rad, Cao, Geiger. "UniComp: A Unified Evaluation of Large Language Model Compression via Pruning, Quantization, and Distillation." EMNLP 2026 Main, arXiv:2602.09130 (v6, 28 Aug 2026) (abstract only) — [arXiv](https://arxiv.org/abs/2602.09130)
- Covers 7 compression techniques and 40+ datasets, scoring performance, reliability (safety, fairness, privacy) and efficiency. [arXiv](https://arxiv.org/abs/2602.09130)
- "Knowledge bias": factual recall is largely preserved, while multi-step reasoning, **multilingual** and **instruction-following** capabilities degrade. The abstract gives no numbers. [arXiv](https://arxiv.org/abs/2602.09130)
- Retained performance does not imply retained reliability. Task-specific calibration gives up to 50% relative reasoning improvement in pruned models. [arXiv](https://arxiv.org/abs/2602.09130)
- Relation: **supports** both arms (multilingual and instruction-following degrade; targeted calibration/data helps, which is analogous to our tool-transcript healing). It is the **closest venue competitor** (EMNLP), but has no agentic/tool axis in the abstract. Check the full text for any function-calling dataset before submission.

**Pruning vs quantization for small models.** Zhou, Kurz, Zhao. "Revisiting Pruning vs Quantization for Small Language Models." Findings of EMNLP 2025, pp. 12055–12070 (abstract only) — [ACL Anthology](https://aclanthology.org/2025.findings-emnlp.645/)
- Covers 6 SLMs (0.5B–3.8B), 7 languages and 7 tasks, comparing SparseGPT, Wanda, GPTQ and AWQ. Quantization consistently beats pruning on fidelity, **multilingual perplexity** and reasoning. The gap narrows on knowledge-heavy tasks. Wanda's parity with SparseGPT does not transfer to SLMs. The authors recommend AWQ and warn against single-metric evaluation. [ACL Anthology](https://aclanthology.org/2025.findings-emnlp.645/)
- A web search summary reported that pruning becomes "increasingly unstable" at 75% sparsity. This was not confirmed on the abstract page. [search snippet via ACL PDF](https://aclanthology.org/2025.findings-emnlp.645.pdf)
- Relation: **supports** (SLM scale, multilingual). It is unstructured/semi-structured post-training pruning only: no width/depth, no tool use.

**Quantization and function calling for small models.** Taheri, Heydari, Naaman, Fatemi. "Small Reasoning Models are Instruction Followers in Function Calling." arXiv:2608.22472, 23 Aug 2026, preprint (abstract only) — [arXiv](https://arxiv.org/abs/2608.22472)
- Proposes IFFC, which delegates function-calling logic to a small instruction-following model. It claims "robust performance under aggressive quantization" for on-device use. [arXiv](https://arxiv.org/abs/2608.22472)
- A search-engine summary reported BFCL v3 drops under quantization (Gemma-3 1B 23.9%→8.7%; Qwen3-0.6B no-think 62.3%→16.8%). **These numbers were not visible on the abstract page and are unverified**; check the PDF before citing. [search snippet](https://arxiv.org/pdf/2608.22472)
- Relation: **supports** (quantization can collapse small-model BFCL scores) if the numbers hold. English-only. It is also a possible baseline mitigation.

**In-vehicle function calling.** Sowti et al. "Optimizing Small Language Models for In-Vehicle Function-Calling." arXiv:2501.02342 (search snippet only) — [arXiv](https://arxiv.org/html/2501.02342v1)
- Depth-pruned Phi-3 mini (~1B params removed), then fine-tuned for function calling, then 4-bit quantized. Reports a "modest decline" from depth pruning. [arXiv](https://arxiv.org/pdf/2501.02342)
- Relation: **supports** our recipe (depth prune + task-targeted healing recovers function calling). It is an industry case study: English-only, no general-ability check.

**LLM-KICK.** Jaiswal, Gan, Du, Zhang, Wang, Yang. "Compressing LLMs: The Truth is Rarely Pure and Never Simple." ICLR 2024, arXiv:2310.01382 (not re-fetched this session; from prior knowledge) — [arXiv](https://arxiv.org/abs/2310.01382)
- Introduces the LLM-KICK benchmark. Perplexity stays nearly flat while knowledge-intensive tasks degrade, even at modest (~25–30%) unstructured sparsity for SparseGPT/Wanda. Quantization is more robust than pruning.
- Relation: **supports** the "perplexity misses capability loss" argument. Pre-agentic; no tool use.

**LLMCBench.** Yang et al. "LLMCBench: Benchmarking Large Language Model Compression for Efficient Deployment." NeurIPS 2024 Datasets & Benchmarks, arXiv:2410.21352 (not re-fetched this session; from prior knowledge) — [arXiv](https://arxiv.org/abs/2410.21352)
- A multi-track compression benchmark (ability, generalization, efficiency, trustworthiness). To my knowledge it has no tool-use or multilingual track. Verify before citing.

**Lost in Execution** (adjacent; uncompressed models). "Lost in Execution: On the Multilingual Robustness of Tool Calling in Large Language Models." arXiv:2601.05366, Jan 2026 (search snippet only) — [arXiv](https://arxiv.org/html/2601.05366)
- Non-English queries raise execution-level errors. Models copy non-English text into parameter values even when they pick the right function. [arXiv](https://arxiv.org/html/2601.05366)
- Relation: **supports** that language induces tool failure even before compression. It does not study compression. Likely covered in more depth by the multilingual-tool-use stream of this review.

### Inferences
- ACBench's "tool use is preserved (1–3%)" headline comes from English T-Eval on mostly ≥7B models with weight-only quantization. Our negative findings plausibly arise outside that regime:
  - structured width pruning (not tested in ACBench);
  - 2B-effective models (where ACBench shows weak baselines);
  - non-English prompts.
  We should frame ACBench as consistent with our results, not contradicted by them.
- Across ACBench, ACE-Compression, UniComp and Zhou et al., the consistent message is that pruning hurts more than quantization, and small or distilled models suffer most. That predicts depth/width-pruned Gemma 4 E2B would be the worst case, which matches our observation.
- None of these papers separates *abstention* (failing to call a tool) from *wrong call*. This decision-level metric is a clean novelty axis.

### Gaps
- No 2025–2026 study found that reports BFCL (v3/v4) for structurally pruned (width/depth) small models.
- The BFCL numbers attributed to arXiv:2608.22472 are unverified (abstract only).
- I did not read the full UniComp or ACE-Compression texts, so I cannot rule out a function-calling dataset inside their 40+ datasets.
- LLMCBench and LLM-KICK details come from prior knowledge, not re-verified this session.

---

## Q2. Compression vs multilingual / low-resource languages

### Takeaway
There is strong, consistent evidence that compression hurts non-Latin-script and low-resource languages disproportionately, and that automatic metrics understate the harm:
- Marchisio et al.: an automatic 1.7% drop corresponds to a 16% drop in human evaluation.
- Marie & Fujita: 2-bit quantization cuts Bengali and Malayalam MT by 16–29 COMET while Japanese and French lose about 2.
- Calibration language matters for both quantization and pruning.

There is a dissent: Borgersen & Goodwin found no disproportionate harm for Llama 3.3 70B. No Urdu-specific results, and almost no Hindi-specific results, were found.

### Cited Findings

**Marchisio et al.** "How Does Quantization Affect Multilingual LLMs?" Findings of EMNLP 2024, pp. 15928–15947, arXiv:2407.03211 (abstract only) — [ACL Anthology](https://aclanthology.org/2024.findings-emnlp.935/), [arXiv](https://arxiv.org/abs/2407.03211)
- Automatic metrics severely underestimate harm: Japanese shows a 1.7% average drop on automatic tasks versus a 16.0% drop in human evaluation of realistic prompts. [arXiv](https://arxiv.org/abs/2407.03211)
- Non-Latin-script languages are hurt worst, and hard tasks (math reasoning) degrade fastest. [arXiv](https://arxiv.org/abs/2407.03211)
- A v1 figure for a 103B model shows a relative drop of 0.7% for Latin scripts versus 1.9% for non-Latin scripts. These numbers come from a search summary of v1 and may have changed in v2. [arXiv v1 HTML](https://arxiv.org/html/2407.03211v1)
- Relation: **strongly supports** both arms. Urdu (Perso-Arabic) and Hindi (Devanagari) are non-Latin; Roman Urdu is the interesting Latin-script exception. The automatic-vs-human gap is directly analogous to our "KL ok, tool use gone."

**Marie & Fujita (NICT).** "The Uneven Impact of Post-Training Quantization in Machine Translation." arXiv:2508.20893, Aug 2025 (full text partly read) — [HTML](https://arxiv.org/html/2508.20893v1)
- Models: Qwen3-1.7B/8B/32B, Llama-3.1-8B and Llama-3.3-70B. Methods: AWQ, BnB NF4, GGUF Q4_K_M/Q2_K and AutoRound. Data: 55 WMT24++ languages. [HTML](https://arxiv.org/html/2508.20893v1)
- 2-bit GGUF:
  - Qwen3-8B EN→X: Bengali 76.1→59.9 and Malayalam 57.9→40.6, versus about −2 for Japanese and −1.6 for French. [HTML](https://arxiv.org/html/2508.20893v1)
  - Llama-3.1-8B EN→Bengali: 75.6→46.2 (−29). [HTML](https://arxiv.org/html/2508.20893v1)
- 4-bit:
  - Llama-3.1-8B X→EN with BnB: Bengali −7.7, Malayalam −9.7, versus ≤1.5 for Japanese and French. [HTML](https://arxiv.org/html/2508.20893v1)
  - Qwen3-1.7B EN→Malayalam: 35.9 → as low as 23.7, depending on method. [HTML](https://arxiv.org/html/2508.20893v1)
- "The worse the baseline score of a language, the more it suffers from quantization." [HTML](https://arxiv.org/html/2508.20893v1)
- Hindi and Urdu are not shown in the detailed results read.
- Relation: **supports**. Indic (Bengali, Malayalam) degradation at small scale (1.7B) is the closest analogue to Urdu/Hindi found. Baseline weakness predicts damage, consistent with our general-Urdu loss.

**Towards Inclusive NLP.** "Towards Inclusive NLP: Assessing Compressed Multilingual Transformers across Diverse Language Benchmarks." arXiv:2507.19699 (search snippet only) — [arXiv](https://arxiv.org/abs/2507.19699)
- Covers Arabic, English and Kannada. Aggressive pruning disproportionately harms low-resource languages, while 8-bit quantization stays within 0.3% of baseline on the Indic benchmark. [arXiv](https://arxiv.org/html/2507.19699)
- Relation: **supports** "pruning hurts LRLs most." It does not test 4-bit or agentic tasks.

**Borgersen & Goodwin.** "English K_Quantization of LLMs Does Not Disproportionately Diminish Multilingual Performance." arXiv:2503.03592 (v4, Jan 2026) (abstract only) — [arXiv](https://arxiv.org/abs/2503.03592)
- Llama 3.3 70B GGUF k-quants with English, Norwegian or Malayalam importance matrices, evaluated on MixEval in English and Norwegian. The authors conclude current practices do not disproportionately harm multilingual performance. [arXiv](https://arxiv.org/abs/2503.03592)
- Relation: **threatens** (counter-evidence). Rebut on scale (70B vs 2B), evaluated languages (Norwegian is high-resource and Latin-script) and task (no tool use).

**Chimoto, Elhoushi, Bassett.** "Calibrating Beyond English: Language Diversity for Better Quantized Multilingual LLMs." EACL 2026 Main, arXiv:2601.18306 (abstract only) — [arXiv](https://arxiv.org/abs/2601.18306)
- GPTQ and AWQ on Llama3.1-8B and Qwen2.5-7B with calibration from 10 languages. Multilingual calibration mixes cut perplexity by up to 3.52 points versus English-only. Matched calibration and evaluation languages give the biggest per-language gains. Some language-quantizer combinations degrade, attributed to differing activation ranges. [arXiv](https://arxiv.org/abs/2601.18306)
- Relation: **supports and offers a mitigation/ablation.** Our calibration and heal data language matters. Also note: they evaluate on *perplexity*, the very metric we argue is insufficient.

**Kurz et al.** "Investigating Language-Specific Calibration for Pruning Multilingual Large Language Models." TACL 2026, arXiv:2408.14398 (search snippet only) — [arXiv](https://arxiv.org/html/2408.14398v4), [TACL PDF](https://aclanthology.org/2026.tacl-1.9.pdf)
- Wanda/SparseGPT on Llama-3-8B and Aya-23-8B. Target-language calibration minimizes pruning error and preserves perplexity, but does **not** always improve downstream tasks. Pruning "re-orders" a model's strong languages. [arXiv](https://arxiv.org/html/2408.14398v4)
- Relation: **strongly supports** "perplexity ≠ downstream" in a multilingual pruning setting. Directly citable for our metric arm.

**Multilingual Brain Surgeon.** "Multilingual Brain Surgeon: Large Language Models Can be Compressed Leaving No Language Behind." arXiv:2404.04748 (search snippet only) — [arXiv](https://arxiv.org/abs/2404.04748)
- English-only calibration causes significant degradation for low-resource languages on BLOOM. Sampling calibration in proportion to the training language distribution improves GPTQ, SparseGPT and Wanda. [ar5iv](https://ar5iv.labs.arxiv.org/html/2404.04748)
- Relation: **supports** (LRLs degrade first under English-calibrated compression).

**UniComp** (see Q1): multilingual capability is among those that degrade. [arXiv](https://arxiv.org/abs/2602.09130)

**Gurgurov et al.** "On Multilingual Encoder Language Model Compression for Low-Resource Languages." IJCNLP-AACL 2025 SRW (search snippet only) — [ACL Anthology](https://aclanthology.org/2025.ijcnlp-srw.5/)
- Combines distillation, structured pruning and vocabulary trimming for encoder models in low-resource languages. Encoder-only, so of limited relevance; cite as a precedent for combined recipes.

### Inferences
- The literature predicts that Urdu (Perso-Arabic, lower-resource) and Hindi (Devanagari) should be hit harder than English under compression. Roman Urdu is an interesting control: it is Latin-script but low-resource and non-standard, so it separates the script effect from the resource effect.
- Two independent strands already say perplexity and automatic metrics understate multilingual harm:
  - Marchisio: automatic vs human evaluation.
  - Kurz: perplexity vs downstream tasks.
  Our "KL kept but tool calls lost" finding extends this to the agentic decision level.
- The dissent (Borgersen & Goodwin) is at 70B with Latin-script Norwegian. It is not strong counter-evidence at the 2B on-device scale.

### Gaps
- No compression study with explicit Urdu results was found. Hindi appears only implicitly (official Llama language support), and Marie & Fujita's Indic results shown are Bengali and Malayalam.
- No study combines compression × multilingual × tool use (see headline flag).
- The exact v2 numbers in Marchisio et al. were not verified (abstract only).

---

## Q3. Vocabulary trimming / pruning embedding rows, and tokenizer disparity

### Takeaway
Vocabulary trimming is reported as near-lossless on LM quality:
- Ushio et al.: ~50% of the vocabulary suffices for mT5/XLM-R tasks.
- The Vocabulary Tax (Nov 2026): a median 89.7% of rows can be removed with ≤2% bits-per-character increase when its certificate passes.

The Vocabulary Tax names Gemma 4 E2B and reports a 1.93 GB "tax." Its warning that naive frequency trimming breaks BPE re-tokenization (1.9× more often than standard checks report) offers a plausible mechanism for our ~1-in-15 tool-decision cost: trimmed tool-call/JSON or Roman-Urdu merges. Neither paper evaluates tool use.

### Cited Findings

**The Vocabulary Tax.** Sattaya Singkul. "The Vocabulary Tax: Safely Trimming Unused Tokens from LLMs for On-Device Use." arXiv:2611.19913, 15 Nov 2026, preprint (abstract only) — [arXiv](https://arxiv.org/abs/2611.19913)
- Measures 1,244 HF generative and ASR models. The median tax is 4.4% of model bytes for models under 0.5B and 2.1% for models over 8B. **Gemma 4 E2B's tax is 1.93 GB.** [arXiv](https://arxiv.org/abs/2611.19913)
- Trimming by writing system is lossless. Trimming to tokens seen in user text removes a median 29.0% of rows (models under 0.5B), but the standard method breaks BPE: new text re-tokenizes differently 1.9× as often as the standard check reports. [arXiv](https://arxiv.org/abs/2611.19913)
- A "merge closure" fix keeps intermediate merge tokens and adds 5.9% more rows. A Good-Turing "trim certificate" predicts the re-tokenization rate with r = 0.996 across 300 settings and 22 languages. It never exceeds a 2% target, whereas prior rules exceed it in 9–13 of 44 settings. [arXiv](https://arxiv.org/abs/2611.19913)
- On 6 models (270M–3B) and 11 languages, where the certificate passes, a median 89.7% of rows are removed with bits-per-character up ≤2.0%. [arXiv](https://arxiv.org/abs/2611.19913)
- Languages: Thai and English deployment framing; 41 languages in the dataset. The abstract does not say whether Urdu or Hindi is included. **No tool use evaluation.** [arXiv](https://arxiv.org/abs/2611.19913)
- Relation:
  - **Threatens** our framing: it claims trimming is "safe" by an LM-quality metric (bits per character) on the very model we use.
  - **Supports** our metric thesis if we show that a BPC/KL-safe trim still flips tool decisions (our 262k→78k trim cost ~1/15 decisions).
  - Must-cite. We should test whether its merge-closure certificate would have flagged our trim.

**Ushio, Zhou, Camacho-Collados.** "Efficient Multilingual Language Model Compression through Vocabulary Trimming." Findings of EMNLP 2023, arXiv:2305.15020 (search snippet only) — [ACL Anthology](https://aclanthology.org/2023.findings-emnlp.981), [arXiv](https://arxiv.org/abs/2305.15020)
- Deleting tokens irrelevant to the target language retains performance with about 50% of the vocabulary. 35% suffices for mT5 QA/QG. Compares pre- vs post-fine-tuning trimming. Tool: vocabtrimmer. [arXiv](https://arxiv.org/abs/2305.15020), [GitHub](https://github.com/asahi417/lm-vocab-trimmer)
- Relation: **precedent**. Task-level, encoder and seq2seq models, no agentic tasks.

**Petrov, La Malfa, Torr, Bibi.** "Language Model Tokenizers Introduce Unfairness Between Languages." NeurIPS 2023, arXiv:2305.15425 (not re-fetched this session; from prior knowledge) — [arXiv](https://arxiv.org/abs/2305.15425)
- The same content can take up to ~15× more tokens in some languages than in English, which raises cost and latency and shrinks effective context.
- Relation: **background** for why Urdu/Hindi prompts are "longer" and thinner per token. A trimmed vocabulary may worsen fertility for Roman Urdu if its subwords are dropped.

**Gurgurov et al. 2025** (see Q2): combines vocabulary trimming with pruning and distillation for low-resource encoders. [ACL Anthology](https://aclanthology.org/2025.ijcnlp-srw.5/)

### Inferences
- A plausible mechanism for our tool-decision loss is that a trim selected from Urdu/English corpus frequency drops intermediate BPE merges or rare tokens used in tool schemas, JSON keys or function names. That changes the tokenization of the *tool-call prefix*, which shifts the call/no-call logit even when average BPC/KL barely move. The Vocabulary Tax's 1.9× under-reporting result makes this testable: re-run our trim with merge closure and check whether the ~1/15 decision loss disappears.
- Roman Urdu is the riskiest script for trimming: it shares Latin tokens with English, but its frequent spellings are non-standard and may sit in rare merges.

### Gaps
- No paper found evaluates vocabulary trimming on tool use or function calling.
- Coverage of Urdu and Roman Urdu in The Vocabulary Tax's 41/22/11-language sets is unknown (abstract only).
- I did not search for tokenizer adaptation papers specific to Urdu or Hindi.

---

## Q4. Do perplexity/KL-based compression metrics predict downstream capability loss?

### Takeaway
No, not reliably. Several independent papers show this:
- Jaiswal et al. 2024: perplexity is flat while knowledge tasks fail.
- Dutta et al. 2024: accuracy hides answer flips. They propose KL and flips, which are well correlated with each other.
- Kurz et al. 2026: the calibration that minimizes perplexity does not always win downstream.
- Marchisio et al. 2024: automatic metrics show 1.7% where humans see 16%.
- ACBench validates perplexity only against its own ranking metrics, not agent success.

Dutta et al. treat KL as the *better* metric. Our case, where KL is preserved but tool calling collapses, would directly challenge KL as a sufficient proxy for agentic behavior. That makes it a strong contribution.

### Cited Findings
- **Dutta, Krishnan, Kwatra, Ramjee. "Accuracy is Not All You Need."** NeurIPS 2024, arXiv:2407.09141 (abstract only) — [arXiv](https://arxiv.org/abs/2407.09141)
  - Compressed models with similar accuracy flip many individual answers and do significantly worse on MT-Bench.
  - Proposes KL divergence and flip rate as distance metrics and reports they are well correlated.
  - Relation: **supports** "aggregate metrics hide behavior change," but **threatens/sharpens** our claim: they endorse KL. We must show KL measured on generic text misses tool-decision flips, perhaps because the decision rests on a few high-leverage tokens.
- **Jaiswal et al. 2024 (LLM-KICK)**, arXiv:2310.01382 — perplexity is insensitive to knowledge-intensive degradation in pruned LLMs (from prior knowledge). [arXiv](https://arxiv.org/abs/2310.01382)
- **Kurz et al. TACL 2026**, arXiv:2408.14398 — target-language calibration minimizes pruning error and perplexity but does not always improve downstream tasks. [arXiv](https://arxiv.org/html/2408.14398v4)
- **Marchisio et al. 2024** — Japanese shows a 1.7% automatic drop versus a 16.0% human-judged drop. [arXiv](https://arxiv.org/abs/2407.03211)
- **ACBench 2025** — reports a perplexity correlation with Top-k ranking metrics but not with agent performance. Its ERank-to-accuracy claim is not clearly borne out by its own table. [HTML](https://arxiv.org/html/2505.19433v2)
- **UniComp 2026** — "performance-reliability decoupling": retained task performance does not imply retained safety, fairness or privacy. [arXiv](https://arxiv.org/abs/2602.09130)
- **Chimoto et al. 2026** and **Zhou et al. 2025** use multilingual *perplexity* as a primary outcome. These are examples of the practice we critique. [arXiv](https://arxiv.org/abs/2601.18306), [ACL Anthology](https://aclanthology.org/2025.findings-emnlp.645/)

### Inferences
- One proposed framing: "decision-token KL" or "call/abstain flip rate." Measure KL restricted to the first assistant token after a tool-bearing system prompt, or the flip rate of the call/no-call decision. This extends Dutta et al.'s flips idea to agentic decisions.
- Our three observations line up as a natural metric study:
  - width-pruned E2B: good KL, no tool calls;
  - vocabulary trim: BPC-safe, ~1/15 decision flips;
  - distillation heal: tool use recovered, general Urdu not.

### Gaps
- No paper found directly tests whether KL to the teacher predicts tool-call accuracy or BFCL after compression.
- The full-text numbers for Dutta et al. (flip rates, KL-flip correlation) were not retrieved.

---

## Q5. Structured pruning + distillation recipes for small models; depth vs width; targeted healing

### Takeaway
NVIDIA's Minitron line is the reference recipe:
- Width pruning beats depth pruning on accuracy, but only after distillation retraining.
- Depth pruning gives larger speedups (2.7× vs 1.8× for Llama-3.1-Minitron-4B).
- The approach needs up to 40× fewer tokens than training from scratch.

Sheared-LLaMA and layer-dropping studies show depth can be cut substantially with light healing on benchmark QA. Targeted calibration or data recovers specific abilities (UniComp: up to +50% relative reasoning). No paper was found reporting that targeted distillation restores tool use but not general multilingual ability; our heal result is novel there.

### Cited Findings
- **Muralidharan, Sreenivas et al. (NVIDIA). "Compact Language Models via Pruning and Knowledge Distillation" (Minitron).** NeurIPS 2024, arXiv:2407.14679 — [arXiv](https://arxiv.org/html/2407.14679v2), [NeurIPS PDF](https://proceedings.neurips.cc/paper_files/paper/2024/file/4822991365c962105b1b95b1107d30e5-Paper-Conference.pdf)
  - Derived from Nemotron-4 15B. Width pruning is better than depth, but only after retraining. Up to 40× fewer training tokens per model than training from scratch. (search snippet)
- **Sreenivas et al. (NVIDIA). "LLM Pruning and Distillation in Practice: The Minitron Approach."** arXiv:2408.11796 — [arXiv](https://arxiv.org/html/2408.11796v3)
  - Llama-3.1-Minitron-4B-Width achieves better overall accuracy than -Depth. Depth gives a 2.7× speedup versus 1.8× for width. (search snippet)
- **Minitron-SSM.** arXiv:2504.11409 — [arXiv](https://arxiv.org/pdf/2504.11409)
  - On hybrid Mamba models (8B→4B), width-only pruning significantly beats depth-only. The best depth+width combination still underperforms width-only. (search snippet)
- **Xia, Gao, Zeng, Chen. "Sheared LLaMA: Accelerating Language Model Pre-training via Structured Pruning."** ICLR 2024, arXiv:2310.06694 (not re-fetched this session; from prior knowledge) — [arXiv](https://arxiv.org/abs/2310.06694)
  - Targeted structured pruning of Llama-2-7B to 1.3B/2.7B, plus continued pre-training with dynamic batch loading over domains. About 50B tokens, a small fraction of from-scratch cost.
- **Layer-dropping (depth) studies:**
  - Gromov et al., "The Unreasonable Ineffectiveness of the Deeper Layers," arXiv:2403.17887 — [arXiv](https://arxiv.org/abs/2403.17887)
  - Men et al., "ShortGPT," arXiv:2403.03853 — [arXiv](https://arxiv.org/abs/2403.03853)
  - (Not re-fetched; from prior knowledge.) Large fractions of deeper layers can be removed with little QA-benchmark loss after light (QLoRA) healing. Generative and reasoning tasks are more fragile.
- **UniComp 2026** — task-specific calibration gives up to 50% relative reasoning improvement in pruned models. [arXiv](https://arxiv.org/abs/2602.09130)
- **Sowti et al. 2025** — depth-pruning Phi-3 mini, then function-calling fine-tuning, gives a modest decline. [arXiv](https://arxiv.org/pdf/2501.02342)

### Inferences
- Our observation that width-pruned E2B kept KL but lost tool calls contrasts with Minitron's "width > depth." Minitron judges by benchmark accuracy after *large-scale* distillation. It does not evaluate tool use or non-English abilities. Our result suggests width pruning may preserve distributional fidelity (KL) while damaging rare-but-critical decision circuits. That hypothesis needs testing.
- Our heal result (tool use recovered, general Urdu not) fits the "targeted data recovers targeted ability" pattern (UniComp calibration, Sowti) and the LRL-fragility literature (Q2). The result is a narrow-heal trade-off, and the user's guidance (memory: "heal must keep general ability") makes it a real deployment concern rather than a footnote.

### Gaps
- No independent (non-NVIDIA) replication of width vs depth was found.
- No Minitron-style paper evaluates function calling or multilingual low-resource abilities after pruning and distillation.
- No paper found reports Gemma 3n / Gemma 4 E2B (MatFormer/PLE architecture) structured pruning results.
