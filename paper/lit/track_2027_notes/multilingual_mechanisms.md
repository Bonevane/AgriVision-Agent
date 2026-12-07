# Why LLM behaviour changes across languages: mechanisms and mitigations relevant to tool-call abstention in lower-resource languages

Scope note: ~16 search/fetch calls. Items marked **[fetched]** had their full text or HTML read this session. **[snippet]** means search snippets or the abstract only. **[prior knowledge]** means a well-known foundation paper cited from memory with its standard arXiv ID, not re-fetched this session. The report writer should check [prior knowledge] IDs before camera-ready. Some 2026 arXiv IDs returned by search (for example 26xx.xxxxx) could not be cross-checked. Treat their details as unverified unless marked [fetched].

---

## Q1. Latent-English / "language of thought" mechanistic work, and mechanistic work on task/behaviour selection by language

### Takeaway
The mechanistic consensus from 2024 to 2026 is a "semantic hub": middle layers hold shared, English-biased representations, while early and late layers are language-specific. Convergence into the hub is weaker for languages typologically distant from English. That weaker convergence is a plausible mechanistic route by which an English-trained decision such as "emit a tool call" fails to fire for Urdu/Hindi inputs. No paper found applies this lens to the *tool-call decision* itself. The closest analogue is the refusal-direction literature (Q3), which shows a behaviour direction learned in English transfers geometrically but not always behaviourally to low-resource languages. This is the gap our logit-level analysis would fill.

### Cited Findings
- **Wendler, Veselovsky, Monea, West (2024). "Do Llamas Work in English? On the Latent Language of Multilingual Transformers." ACL 2024, arXiv 2402.10588.** [prior knowledge] With the logit lens on Llama-2, non-English prompts pass through middle layers where English tokens decode with high probability before the output switches to the target language. The authors frame this as an English-biased "concept space", not literal translation. *Relation: supports.* This is the foundational motivation for an English pivot. — [arXiv](https://arxiv.org/abs/2402.10588)
- **Wu, Yu, Yogatama, Lu, Kim (2025). "The Semantic Hub Hypothesis: Language Models Share Semantic Representations Across Languages and Modalities." ICLR 2025, arXiv 2411.04986.** [snippet] Representations of semantically equivalent inputs in different languages are similar in intermediate layers. The logit lens can read this space in the model's dominant pretraining language, usually English. The effect extends to arithmetic, code and visual/audio inputs. The paper also reports causal interventions in the shared space. *Relation: supports* the idea that task decisions are made in a shared, English-anchored space. Code and tool schemas would plausibly live there too. — [arXiv](https://arxiv.org/abs/2411.04986); [ICLR proceedings](https://proceedings.iclr.cc/paper_files/paper/2025/file/84fb08ae30ab266953d1ff72eb0611b1-Paper-Conference.pdf)
- **"The Transfer Neurons Hypothesis: An Underlying Mechanism for Language Latent Space Transitions in Multilingual LLMs" (arXiv 2509.17030, 2025).** [snippet] In LLaMA-3-8B, Dutch and Italian latent spaces stay close to English even in early and final layers. Japanese and Korean do not fully converge into the shared space even in middle layers. Specific "transfer neurons" are proposed to move representations into and out of the English-centric space. *Relation: supports/differentiates.* This predicts that typologically distant, non-Latin-script languages (Urdu in Perso-Arabic script, Hindi in Devanagari) reach the shared decision space less completely. That is a testable mechanistic hypothesis for our abstention effect. Roman Urdu is an interesting middle case: Latin script, but non-English lexicon. — [arXiv](https://arxiv.org/pdf/2509.17030)
- **"The Interlingua Hypothesis: LLMs Translate via a Latent Task-agnostic Feature Space" (arXiv 2609.00515, 2026).** [snippet; title only] Appeared only in result lists, so not characterised. — [arXiv](https://arxiv.org/pdf/2609.00515)
- **Exploring Language-Agnosticity in Function Vectors: A Case Study in Machine Translation (arXiv 2604.19678, 2026).** [snippet] Function vectors extracted from one English→X translation direction improved translation into several other target languages. Top-ranked FV attention heads overlap heavily across directions. *Relation: supports* the claim that *task* representations (not just semantics) are partly language-agnostic, so "call a tool" could be a shared task vector. Methodologically, this suggests extracting a "tool-call" FV in English and injecting it into Urdu contexts. — [arXiv](https://arxiv.org/pdf/2604.19678)
- **Cross-lingual Functional Vectors for Emotion Detection in LLMs (arXiv 2608.29613, 2026).** [snippet] Function vectors from one language steer multi-label emotion recognition in another, with substantial gains. Each LLM has a fairly stable band of attention heads that works across languages. *Relation: supports (method precedent).* — [arXiv](https://arxiv.org/abs/2608.29613)
- **Target-Language Generation in Multilingual Models: Activation Steering and Optimal Control (arXiv 2609.16967, 2026).** [title only, from search list] — [arXiv](https://arxiv.org/pdf/2609.16967)
- **Language-specific neurons.** Tang et al. (2024), "Language-Specific Neurons: The Key to Multilingual Capabilities in LLMs" (ACL 2024, arXiv 2402.16438), introduced LAPE (Language Activation Probability Entropy). Deactivating a language's neurons degrades that language. Boosting them steers output language. [snippet] — [arXiv](https://arxiv.org/pdf/2402.16438)
- **"Language Arithmetics" (arXiv 2507.22608, 2025)** studies Llama-3.1-8B, Mistral-Nemo-12B and Aya-Expanse-8B/32B across 21 languages. It replaces zero-ablation with graded steering factors and reports "fallback" mechanisms for language selection when neurons are progressively deactivated. Cross-lingual neuron steering improved downstream performance. [snippet] — [arXiv](https://arxiv.org/html/2507.22608v1)
- **"Unveiling the Influence of Amplifying Language-Specific Neurons" (arXiv 2507.22581, 2025)** covers 18 languages and 3 models. Amplification steers output toward nearly all tested languages and helps low-resource languages, but gives limited benefit for cross-lingual transfer. [snippet] — [arXiv](https://arxiv.org/abs/2507.22581v1)
- **CLaS-Bench (arXiv 2601.08331, 2026)** benchmarks language-steering methods (language neurons vs residual-stream directions) for controlling output language. [snippet] — [arXiv](https://arxiv.org/pdf/2601.08331v1)
- Other foundations to cite [prior knowledge, not fetched]:
  - Belrose et al. 2023, Tuned Lens. A better-calibrated alternative to the logit lens, relevant for a layer-wise analysis of the tool-call token. — [arXiv 2303.08112](https://arxiv.org/abs/2303.08112)
  - Zhao et al. 2024, "How do LLMs handle multilingualism?" (NeurIPS 2024). Proposes the MWork framework: understand in a multilingual way, "think" in English in the middle layers, then generate in the target language. — [arXiv 2402.18815](https://arxiv.org/abs/2402.18815)
  - Dumas et al. 2024/25, "Separating Tongue from Thought". Activation patching shows language and concept are separable in the residual stream. — [arXiv 2411.08745](https://arxiv.org/abs/2411.08745)
  - Schut et al. 2025, "Do Multilingual LLMs Think in English?". Finds key decisions are made in an English-proximal representation space, and steering works better with English-derived vectors. — [arXiv 2502.15603](https://arxiv.org/abs/2502.15603)

### Inferences
- Mechanistic hypothesis for the paper: the tool-call decision is a "behaviour" feature learned almost entirely from English post-training data. It sits in the shared middle-layer space. For Urdu/Hindi inputs, incomplete convergence into that space (Transfer Neurons; Wendler) gives a weaker projection onto the "call tool" direction. At the first decision token, this shows up as a lower logit for the tool-call opener (for example `<tool_call>` or `{"name"`) relative to natural-language tokens. The logit lens or tuned lens on that single decision token, run across the factorial cells, is a natural, cheap analysis.
- Function-vector and steering precedents suggest a mitigation and causal test. Extract an English "call-tool" direction (mean difference of activations on tool-call vs no-call English prompts) and add it in Urdu contexts. If abstention is recovered, that is causal evidence that the representation is present but under-activated. If not, the problem is at input understanding.
- A Roman Urdu condition separates *script* from *language* effects. Roman Urdu shares the Latin script with English but not the vocabulary. Its position on the convergence spectrum is unstudied.

### Gaps
- No mechanistic paper found on *tool-call / function-call decision* representations, or on format or behaviour selection, as a function of input language. Searches for "probing intent to call a tool" turned up nothing relevant in the call budget. This is a novelty opportunity, and the report writer should flag it as such, not as absence of evidence.
- Full text of the Schut et al., Dumas et al. and Interlingua papers was not checked in this session.
- No mechanistic study found covering Urdu or Roman Urdu specifically.

---

## Q2. Translate-test / English pivoting / self-translate; cross-lingual consistency; language confusion; code-switching and romanized inputs

### Takeaway
English pivoting is an established and usually effective strategy. Self-translate shows that models do better when they translate their own input into English first. The most directly relevant 2026 paper (Lost in Execution) finds that pre-translating the query to English is the most effective mitigation for multilingual tool-calling failures, but no strategy fully restores English performance. Language confusion and romanization work shows that output-language control and script are separate failure axes, which our factorial design should isolate.

### Cited Findings
- **Etxaniz, Azkune, Soroa, Lopez de Lacalle, Artetxe (2023/24). "Do Multilingual Language Models Think Better in English?" NAACL 2024, arXiv 2308.01223.** [prior knowledge] In "self-translate", the model first translates its non-English input to English and then solves the task. This consistently beats direct inference across models and tasks. *Relation: supports* the English pivot and is a direct precedent. Differentiates: it covered classification/QA, not agentic tool use, and not small on-device models. — [arXiv](https://arxiv.org/abs/2308.01223)
- **Luo et al. (2026). "Lost in Execution: On the Multilingual Robustness of Tool Calling in Large Language Models." arXiv 2601.05366 (preprint, no venue listed).** [fetched] Extends BFCL to Chinese, Hindi and Igbo. Models: GPT-5 family, DeepSeek V3.2, Llama 3.1 8B/70B, Qwen3 8B–80B, Granite 4. Fully translated queries "substantially increase execution-level errors". The dominant error is *parameter value language mismatch*, where non-English tokens are copied into English-only arguments. **Abstention is not reported as an error category.** Mitigations:
  - PT (instruct English output): inconsistent compliance.
  - PRE (translate the query first): generally most effective, but adds semantic drift.
  - POST (translate argument values after the call): weaker than PRE.
  - PAR (keep parameter strings in English): sometimes matches English for strong models.
  - None fully recovers English performance. For Hindi, mismatch is the second most frequent of the three languages.
  - Exact accuracy numbers are only in figures, which were not readable.
  
  *Relation: closest prior work. Partly threatens novelty* (English-pivot mitigation for multilingual tool calling exists). *Differentiates:* it studies argument errors rather than *abstention*, large models rather than small on-device ones, has no Urdu or Roman Urdu, no factorial over answer-language and system-prompt language, and no mechanistic analysis. — [arXiv HTML](https://arxiv.org/html/2601.05366v1)
- **Marchisio et al. (2024). "Understanding and Mitigating Language Confusion in LLMs." EMNLP 2024, arXiv 2406.20052.** [snippet] Introduces the Language Confusion Benchmark (15 languages). Measures line-level and word-level confusion, where the model answers in the wrong language. Few-shot prompting, multilingual SFT and preference tuning each reduce it only partly. *Relation: supports* the claim that an English-centric pull exists at the output level. Use it to measure whether our "answer in Urdu" instruction is obeyed independently of tool calling. — [ACL Anthology](https://aclanthology.org/2024.emnlp-main.380/); [arXiv](https://arxiv.org/abs/2406.20052v1)
- **"Mechanistic Understanding and Mitigation of Language Confusion" (arXiv 2505.16538, 2025).** [snippet] Identifies "confusion points", the positions where an unwanted language switch occurs. Finds last-layer neurons whose activity predicts whether a language transition succeeds, and uses them for mitigation. *Relation: method precedent* for token-position-specific analysis. The tool-call decision token is analogously a single critical position. — [arXiv](https://arxiv.org/html/2505.16538v2)
- **Multi-turn language confusion (ACL MME workshop 2026).** [snippet] Five frontier models follow the query language when switching *into* a foreign language (89–99%) but diverge when switching back to English. *Relation: relevant to multi-turn designs* where tool results (English JSON) are interleaved with Urdu conversation. — [ACL Anthology](https://aclanthology.org/2026.mme-main.13.pdf)
- **Husain et al. (2024). "RomanSetu: Efficiently Unlocking Multilingual Capabilities of LLMs via Romanization." ACL 2024, arXiv 2401.14280.** [snippet] Continued pretraining of Llama-2 on romanized Indic text. Romanized text has lower token fertility and performs competitively. Multi-script prompting (romanized plus native) improves performance. The paper argues that romanized text aligns better with English representations. *Relation: supports* a hypothesis that Roman Urdu may behave closer to English than Nastaliq Urdu does. If our data show Roman Urdu abstaining *as much as* native script, that is an interesting differentiating result. — [ACL Anthology](https://aclanthology.org/2024.acl-long.833); [arXiv](https://arxiv.org/abs/2401.14280)
- Roman Urdu caveats: Roman Urdu has no standard orthography, so spelling varies widely. In an idiom-translation study, native-script Urdu gave more accurate translations than Roman Urdu. — [arXiv 2510.17460](https://arxiv.org/pdf/2510.17460). Transliteration variance (for example pani / paani / paanee) fragments tokens. — [ACL Findings 2026](https://aclanthology.org/2026.findings-acl.1176.pdf) [snippet]
- **Urdu LLM evaluation:** "Generalists vs. Specialists: Evaluating LLMs for Urdu" (arXiv 2407.04459) covers 7 classification and 7 generation tasks but no function calling. [snippet] — [arXiv](https://arxiv.org/html/2407.04459v3)

### Inferences
- The English pivot is *not* novel as a mitigation per se (Etxaniz; Lost in Execution PRE). The contribution must be:
  - abstention as the failure mode;
  - small on-device models;
  - Urdu, Roman Urdu and Hindi;
  - a factorial decomposition showing *which* language slot (question vs answer-instruction vs system/tool description) drives abstention;
  - mechanistic evidence.
- Lost in Execution's finding that the "respond in English" instruction (PT) has inconsistent compliance hints that the answer-language instruction interacts with the decision. Our factorial can measure this directly.
- Recommended factorial controls: native-script vs romanized Urdu, and Hindi vs Urdu. These are spoken near-identically, so the comparison isolates script and resource level while holding the language roughly constant. A self-translate arm (the model translates its own input) can sit alongside an external-MT pivot.

### Gaps
- No study found of Roman Urdu or Roman Hindi input effects on tool calling or agentic behaviour.
- Lost in Execution's numeric results are in figures that were not readable. Check the PDF.
- Recent cross-lingual consistency benchmarks (for example on factual or behavioural consistency) were not searched due to budget.

---

## Q3. Behaviours that differ by language: safety refusals, instruction following, reasoning language, English-centric post-training, and agentic/tool behaviour

### Takeaway
Many post-trained *behaviours* degrade or change in non-English and low-resource languages. These include refusal, format and instruction compliance, reasoning-language choice, and tool use. Multilingual agent benchmarks from 2025–2026 now document large tool-use gaps, including **missing required calls**. The refusal literature gives the closest mechanistic template: a behaviour direction learned in English is geometrically shared but behaviourally weaker in low-resource languages. Our tool-abstention phenomenon fits squarely in this "English-centric post-training does not transfer" family.

### Cited Findings
**Tool use / agents (directly relevant)**
- **Kulkarni, Mazzia, Gaspers, Hench, FitzGerald (2025). "MASSIVE-Agents: A Benchmark for Multilingual Function-Calling in 52 Languages." Findings of EMNLP 2025 (pp. 20193–20215).** [snippet] A BFCL-format conversion of MASSIVE. The best model (Nova Premier) averages 34.05% AST accuracy across languages: English 57.37%, Amharic 6.81%. Some smaller models score zero on hard languages. *Relation: supports* the phenomenon at scale. Check whether Urdu/Hindi are included; MASSIVE's 52 languages include both, but this was not verified. — [ACL Anthology](https://aclanthology.org/2025.findings-emnlp.1099)
- **Kuang et al. (2026). "BabelArena: A Large-Scale Multilingual Benchmark for LLM Agents." arXiv 2609.23490 (v3, Nov 2026).** [fetched] Covers 23 languages in three resource tiers, with Hindi as medium-resource. No Urdu. Frontier models only.
  - Lower-resource languages show larger shares of tool-use and control-flow errors.
  - For GPT-5.6-Terra, **"missing required calls" is the top subtype at 22% of failures**.
  - Low-resource runs use 1.31–1.80× more tool calls on DeepPlanning, and 53.7–68.7% of searches return empty results (vs 6.1–17.1% in English).
  - English accounts for 91.2% of annotated language switches, mostly in text before tool calls.
  - Explicitly language-related errors make up only 3–5% of failures.
  - Failure annotations were made by an LLM (Gemini).
  
  *Relation: strong support.* Missing tool calls are a documented failure even for frontier models. *Differentiates:* frontier rather than small models, no Urdu, no English-pivot test. — [arXiv HTML](https://arxiv.org/html/2609.23490)
- **Nacar et al. (2026). "From Language to Action in Arabic: Reliable…" (AISA-AR-FunctionCall) arXiv 2603.16901.** [fetched] Baseline FunctionGemma-270M, a small on-device-class model, on Arabic: >87% of outputs were not valid structured calls, tool-selection accuracy was <8%, and parse failures were 80.7% of errors. Arabic fine-tuning cut parse failures to <1% and raised function-name accuracy to 0.62–0.76. It also increased tool hallucination to 24.7%. No English-pivot baseline. *Relation: strong support* that small models collapse on tool calling in non-English (an Arabic-script language close to Urdu script). Also shows the fine-tuning alternative to pivoting and its side effect (hallucinated calls). Useful as a "mitigation via fine-tuning" comparator. — [arXiv HTML](https://arxiv.org/html/2603.16901v1)
- "Arabic Prompts with English Tools: A Benchmark" (arXiv 2601.05101). An Arabic extension of BFCL, which notes that tool-calling evaluation is almost exclusively English. [snippet; not read] — [arXiv](https://arxiv.org/html/2601.05101v1)
- Other multilingual agent benchmarks [snippet]: Ticket-Bench (6 major languages; [arXiv 2509.14477](https://arxiv.org/abs/2509.14477)); BenchMAX tool-use track (low-resource F1 notably lower; [arXiv 2502.07346](https://arxiv.org/html/2502.07346v1)); SEATauBench (low-resource SE Asian tau-bench; [arXiv 2606.28715](https://arxiv.org/pdf/2606.28715)); GAIA-v2-LILT ([arXiv 2604.24929](https://arxiv.org/pdf/2604.24929)).

**English-centric post-training**
- **Dhaliwal, Chaurasia, Qin, Hong, Butler (2026). "English is Not All You Need: Systematically Exploring the Role of Multilinguality in LLM Post-Training." arXiv 2604.13286 (v1 Apr 2026, v2 Sep 2026).** [abstract fetched] 220 SFT runs on parallel multilingual data for math reasoning **and API calling**, with models up to 8B. English-only post-training is typically suboptimal. Adding even one non-English language helps both English and cross-lingual performance. Gains for typologically distant low-resource languages are limited. *Relation: supports* the causal story (English-only tool-use SFT, so behaviour is weak elsewhere). Also a mitigation comparator to the pivot. — [arXiv abs](https://arxiv.org/abs/2604.13286)

**Instruction following / format compliance**
- **Zeng et al. (2025). "Marco-Bench-MIF: On Multilingual Instruction-Following Capability of LLMs." ACL 2025 (2025.acl-long.1172), arXiv 2507.11882.** [snippet] A localized IFEval in 30 languages, tested on 20+ LLMs. There is a 25–35% accuracy gap between high- and low-resource languages. Key challenges include formatting fragility and structural-task disparity. *Relation: supports.* Format compliance, which includes emitting tool-call JSON, degrades in low-resource languages. — [ACL Anthology](https://aclanthology.org/2025.acl-long.1172/); [arXiv](https://arxiv.org/html/2507.11882v1)
- **Dussolle et al. (2025). "M-IFEval: Multilingual Instruction-Following Evaluation." arXiv 2502.04688 (NAACL 2025 Findings per my prior knowledge; venue not verified).** [snippet] Covers French, Japanese and Spanish with language-specific instructions. Performance varies widely across languages and instruction types. — [arXiv](https://arxiv.org/abs/2502.04688v1)

**Safety / refusal (behaviour-direction analogue)**
- **Yong, Menghini, Bach (2023). "Low-Resource Languages Jailbreak GPT-4." arXiv 2310.02446 (NeurIPS 2023 SoLaR workshop).** [prior knowledge] Translating unsafe prompts into low-resource languages bypassed GPT-4 safeguards about 79% of the time, vs under 1% in English. *Relation: supports* the general claim that English-trained behaviours fail to fire in low-resource languages. Refusal is the "behaviour not triggered" analogue of tool abstention. — [arXiv](https://arxiv.org/abs/2310.02446)
- **Deng, Zhang, Pan, Bing (2024). "Multilingual Jailbreak Challenges in Large Language Models." ICLR 2024, arXiv 2310.06474.** [prior knowledge] Unsafe output rates rise as language resource level falls. Includes intentional (attack) and unintentional scenarios. The authors propose the Self-Defence multilingual training framework. — [arXiv](https://arxiv.org/abs/2310.06474)
- **Arditi et al. (2024). "Refusal in Language Models Is Mediated by a Single Direction." NeurIPS 2024, arXiv 2406.11717.** [prior knowledge] Refusal is mediated by one residual-stream direction found by difference of means. *Method template* for finding a "tool-call direction". — [arXiv](https://arxiv.org/abs/2406.11717)
- **Wang et al. (2025). "Refusal Direction is Universal Across Safety-Aligned Languages." NeurIPS 2025, arXiv 2505.17306.** [snippet] Uses PolyRefuse (14 languages). An English-extracted refusal direction ablates refusal in other languages, and refusal vectors are near-parallel across languages. Cross-lingual jailbreaks are explained by *weaker separation of harmful vs harmless representations* in non-English, not by a missing direction. *Relation: key mechanistic template.* By analogy, Urdu prompts may project weakly onto a shared "needs-a-tool" direction instead of lacking it. This is directly testable with the same methodology. — [arXiv](https://arxiv.org/pdf/2505.17306); [OpenReview](https://openreview.net/forum?id=eWxKpdAdXH)
- **Follow-ups (2026) [snippet, unverified details]:**
  - "Is Refusal Direction Universal across Low-Resourced Languages?" (arXiv 2610.28897). Transfer is asymmetric and depends on the source language's alignment. Geometric and behavioural universality come apart.
  - "When Safety Speaks a Language" (arXiv 2608.29936). Universality holds only where safety and language identity are weakly entangled. Cross-lingual sharing peaks in middle layers.
  - "What Gets Lost in the Mix" (arXiv 2612.02865). Code-mixed/blended inputs; steering transfer does not guarantee equal safety.
  - "The Illusion of Cross-Lingual Safety in Low-Resource Languages" (arXiv 2608.11146).
  - "Safety Kernel" (arXiv 2610.24614).
  
  *Relation: supports.* The "geometric vs behavioural universality" distinction is exactly the framing to test for tool-call directions. — [2610.28897](https://arxiv.org/pdf/2610.28897); [2608.29936](https://arxiv.org/pdf/2608.29936); [2612.02865](https://arxiv.org/html/2612.02865); [2608.11146](https://arxiv.org/pdf/2608.11146); [2610.24614](https://arxiv.org/pdf/2610.24614)

**Reasoning language**
- **Qi et al. (2025). "When Models Reason in Your Language: Controlling Thinking Trace Language Comes at the Cost of Accuracy." Findings of EMNLP 2025, arXiv 2505.22888.** [snippet] Large reasoning models often switch to English or fragment when reasoning in other languages. Forcing reasoning into the user's language lowers accuracy. Light post-training partly fixes language matching but keeps the trade-off. *Relation: supports* "instruction to use language X shifts the model into a worse mode". This is directly analogous to our answer-language-instruction factor. — [arXiv](https://arxiv.org/html/2505.22888v1); [ACL Anthology](https://aclanthology.org/2025.findings-emnlp.1103.pdf)
- **Barua et al. (2025). "Long Chain-of-Thought Reasoning Across Languages." arXiv 2508.14828.** [snippet] Covers 9 languages. Compares English reasoning on non-English input against target-language reasoning. Fine-tuning on English traces translated into the target language beats traces distilled directly in that language. — [arXiv](https://arxiv.org/html/2508.14828v2)
- ReasonXL (arXiv 2604.12378, 2026) [snippet]: most LLMs still reason in English on non-English problems, and scarce non-English reasoning data is the bottleneck. — [arXiv](https://arxiv.org/html/2604.12378). Also arXiv 2510.20647 [abstract only]: models default to English reasoning on non-English questions. — [arXiv](https://arxiv.org/abs/2510.20647)

### Inferences
- Strongest framing: tool calling is a post-trained behaviour like refusal and format compliance. All such behaviours are documented to weaken in low-resource languages (Yong; Deng; Marco-Bench-MIF; BabelArena). Our paper adds the first controlled decomposition for *tool abstention* specifically, in small on-device models.
- The reasoning-language trade-off (Qi et al.) and the inconsistent "respond in English" compliance (Lost in Execution) both suggest that the *answer-language instruction* factor may itself suppress tool calls. A "respond in Urdu" instruction can push the model into a "chat in Urdu" mode where the English-learned tool format is less likely. The factorial design is well motivated by this.
- **Threat:** BabelArena and MASSIVE-Agents already show multilingual tool-use gaps, and Lost in Execution already tests translate-first. Reviewers will ask what is new. Answer: abstention specifically, on-device small models, South Asian scripts plus Roman Urdu, the factorial attribution, and the logit-level mechanism.
- **Confound to address:** some "abstention" may be parse failure, for example malformed JSON that the harness counts as "no call". Nacar et al. found 80.7% of baseline errors were parse failures in a 270M model. Separate *no attempt* from *malformed attempt* in the metrics.

### Gaps
- No paper found isolating *abstention* (choosing not to call when a call is required) as a distinct multilingual failure, beyond BabelArena's "missing required calls" subtype for frontier models.
- No study found on whether system-prompt or tool-description *language* affects calling rates. The tool-description-language factor appears unstudied (only Lost in Execution's PAR variant touches it).
- Whether MASSIVE-Agents includes Urdu/Hindi results for small models was not verified.

---

## Q4. Methods to study it: steering vectors, activation patching, logit lens, probing for "intent to call a tool"

### Takeaway
Off-the-shelf methods map cleanly onto the proposed analysis:
- logit lens or tuned lens on the first decision token;
- difference-of-means "behaviour directions" (from the refusal literature) and cross-lingual projection analysis;
- activation patching between English and Urdu runs (language/concept separation work);
- function-vector injection for causal recovery.

No prior work found that probes or steers a tool-call decision, so the method is borrowed and the target is new.

### Cited Findings
- **Difference-of-means direction plus ablation/addition:** Arditi et al. 2024 ([arXiv 2406.11717](https://arxiv.org/abs/2406.11717)) [prior knowledge]. Cross-lingual application with PolyRefuse in Wang et al. 2025 ([arXiv 2505.17306](https://arxiv.org/pdf/2505.17306)) [snippet]: extract in English, apply in other languages, and compare separation of positive vs negative classes per language.
- **Geometric vs behavioural universality** as an analysis axis: arXiv 2610.28897 [snippet] — [arXiv](https://arxiv.org/pdf/2610.28897)
- **Logit lens / latent language:** Wendler et al. 2024 ([arXiv 2402.10588](https://arxiv.org/abs/2402.10588)) [prior knowledge]; semantic hub causal interventions in Wu et al. 2025 ([arXiv 2411.04986](https://arxiv.org/abs/2411.04986)) [snippet]; Tuned Lens ([arXiv 2303.08112](https://arxiv.org/abs/2303.08112)) [prior knowledge].
- **Function vectors across languages:** arXiv 2604.19678 and 2608.29613 [snippet]. A task vector from one language steers another, and a stable band of heads carries it. — [2604.19678](https://arxiv.org/pdf/2604.19678); [2608.29613](https://arxiv.org/abs/2608.29613)
- **Language neurons / steering for output language:** LAPE (Tang et al. 2024, [arXiv 2402.16438](https://arxiv.org/pdf/2402.16438)); Language Arithmetics ([arXiv 2507.22608](https://arxiv.org/html/2507.22608v1)); CLaS-Bench for comparing steering methods ([arXiv 2601.08331](https://arxiv.org/pdf/2601.08331v1)) [snippet]. Relevant as a control: can we steer *output* language to Urdu while keeping the tool decision English-like?
- **Position-specific neuron analysis** at "confusion points": arXiv 2505.16538 [snippet] — [arXiv](https://arxiv.org/html/2505.16538v2)
- **Removing language identity** from representations (LEACE, then optimal-transport alignment): arXiv 2609.06381 [snippet] — [arXiv](https://arxiv.org/pdf/2609.06381)

### Inferences
Suggested analysis pipeline (inference, not from a single source):
1. **Decision-token logit gap.** At the first assistant token, compute log p(tool-call opener) − log p(best non-call token) per factorial cell. This is a continuous measure of abstention that is more sensitive than binary call rate, and it lets a regression/ANOVA attribute variance to question-language × answer-instruction × system-language.
2. **Layer-wise lens.** Apply the tuned/logit lens on that position to find where the English and Urdu trajectories diverge (early = comprehension failure; late = decision/format failure).
3. **"Needs-tool" direction.** Use difference of means on English call vs no-call prompts. Measure the projection of Urdu/Roman Urdu/Hindi prompts, separately for "should call" and "should not call", and test separation, following Wang et al. 2025.
4. **Causal tests.**
   - Add the English direction in Urdu runs: does abstention recover?
   - Patch middle-layer residuals from the English-pivot run into the Urdu run.
   - Ablate the direction in English: does the model abstain?
5. **Language-identity control.** Remove language identity via LEACE, or steer output language with neurons, to see whether abstention is tied to language identity or to comprehension.
6. **Separate failure types.** Distinguish no-call vs malformed-call vs wrong-argument-language, following the Lost in Execution and BabelArena taxonomies.

On-device-scale models (roughly 0.3–4B) make full-activation analyses cheap. The logit-lens literature mostly used 7B+ Llama models, so small-model behaviour of the latent-English effect is itself a minor contribution.

### Gaps
- No paper found that trains a probe for "intent to call a tool" or "requires function" in any language. Not found in the call budget; the report writer should treat this as likely novel but not exhaustively verified.
- Whether latent-English effects hold in very small models (under 1B, e.g. FunctionGemma-270M, Gemma 3n) is not established in the sources found.
- Tuned-lens availability for Gemma-family on-device models was not checked.
