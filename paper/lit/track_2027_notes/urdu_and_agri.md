# Urdu / Roman Urdu / Hindi–Urdu NLP and LLM evaluation (A) + LLM agricultural advisory systems (B)

Research date: 7 Dec 2026. Roughly 20 searches and fetches. Most findings come from arXiv abstract pages or search-result snippets. Full PDFs were **not** read unless a fetch is noted. Relation tags: **[supports]** = backs our motivation or design, **[threatens]** = overlaps our novelty claim, **[differentiates]** = nearby work we can position against.

## A1. Urdu LLM benchmarks and Urdu LLMs, 2024–2026

### Takeaway
Urdu evaluation grew quickly in 2025–2026: knowledge (UrduMMLU), linguistic competence (UrBLiMP), factuality (UrduFactCheck), idioms, and model papers (Alif, Qalb, UrduLLaMA, UrduLM). All of them test knowledge or generation. None tests tool use or agentic behaviour, and only the idioms paper compares Urdu script with Roman Urdu.

### Cited Findings
- **UrduMMLU** (Tabassum, Ahmad, Iqbal, Aijaz, Ahsan, Nakov), arXiv 2606.07167, EMNLP 2026 according to the abstract page. 26,389 native Urdu MCQs (not translated) across 26 subjects and 5 domains. 30 LLMs were tested zero-shot under both English and Urdu prompts. The best model, Gemini-3.5-Flash, scored about 90.2–90.5% and no other model passed 85%. The best open model trailed by 7.8–9.1 points. Many models dropped 25–40 points on Urdu-centred humanities compared with STEM, and few-shot prompting helped only modestly. The abstract page gives no Roman Urdu or Hindi comparison. **[differentiates]** It covers knowledge only and is the main recent Urdu benchmark to cite. **[supports]** It gives evidence of regional-context gaps. — [arXiv 2606.07167](https://arxiv.org/abs/2606.07167) (abstract page fetched)
- **UrBLiMP**, arXiv 2508.01006 (Aug 2025). 5,696 Urdu minimal pairs covering 10 syntactic phenomena, built from the Urdu Treebank, with 96.10% inter-annotator agreement. **[differentiates]** — [arXiv 2508.01006](https://arxiv.org/abs/2508.01006) (search snippet only)
- **Evaluating LLMs on Urdu Idioms**, arXiv 2510.17460 (Oct 2025). 4,000 Urdu→English idiom pairs in **both Perso-Arabic and Romanized script**. LLMs beat NMT, but Roman Urdu translated worse than native script because of inconsistent spelling and phonetic ambiguity (scored with COMET/XCOMET). **[supports]** This is the closest prior script comparison inside Urdu, but it covers MT only. — [arXiv 2510.17460](https://arxiv.org/abs/2510.17460) (snippet)
- **UrduFactCheck** (UrduFactBench, UrduFactQA), arXiv 2505.15063, EMNLP 2025 Findings according to the snippet. An agentic fact-checking pipeline with 12 LLMs, where proprietary models beat open ones. **[differentiates]** It is "agentic" in the retrieval-pipeline sense and is not a tool-calling benchmark. — [arXiv 2505.15063](https://arxiv.org/html/2505.15063v2) (snippet)
- **Alif**, an Urdu instruction-tuned LLM built with multilingual synthetic-data distillation, arXiv 2510.09051. It is compared against Llama-3.1-8B-Instruct, with GPT-4o as judge calibrated by human feedback. — [arXiv 2510.09051](https://arxiv.org/pdf/2510.09051) (snippet)
- **Qalb**, an Urdu LLM built by continued pretraining of LLaMA-3.1-8B, arXiv 2601.08141, also in ACM DL (doi 10.1145/3839365). The authors report a weighted average of 90.34 on 7 Urdu tasks against 87.1 for Alif. An informal third-party evaluation (320 prompts, half Urdu script and half Roman Urdu) found Urdu-script and Roman Urdu performance "surprisingly close". This is not peer-reviewed. — [arXiv 2601.08141](https://arxiv.org/pdf/2601.08141); [ACM DL](https://dl.acm.org/doi/10.1145/3839365); [independent eval repo](https://github.com/fawad-Laal/Qalb-Urdu)
- **UrduLLaMA 1.0**, arXiv 2502.16961. Covers dataset curation and evaluation in a low-resource setting, with an MT focus. — [arXiv 2502.16961](https://arxiv.org/html/2502.16961) (snippet)
- **UrduLM**, a resource-efficient monolingual Urdu LM, arXiv 2601.17664. It reports that multilingual tokenizers need 2–3x more tokens per Urdu word (see A4). — [arXiv 2601.17664](https://arxiv.org/html/2601.17664v1)

### Inferences
- The Urdu benchmark field (UrduMMLU, Qalb, Alif) is crowded on knowledge and generation and empty on agentic and tool-use tasks. That gap is our opening.
- Qalb and Alif are natural Urdu-specialised baselines to include in a tool-use benchmark, alongside multilingual open models such as Gemma, Qwen and Llama. Checking whether Urdu continued pretraining helps or hurts function calling would be a novel result in itself.

### Gaps
- I could not locate the "Evaluation of LLMs on Urdu-English" paper from IndoNLP 2025 in this session. A direct ACL Anthology search of the 2025.indonlp volume is needed.
- I did not search for Pakistani LLM efforts beyond Qalb and Alif, or for Urdu instruction-tuning datasets such as translated Alpaca or Aya-Urdu subsets.
- I did not open the UrduMMLU related-work section, so its list of Urdu benchmarks is unverified.

## A2. Roman Urdu datasets and Roman Urdu in LLMs

### Takeaway
Roman Urdu is clearly under-served. The best recent evidence is that LLMs, including LLM-as-judge, treat Roman Urdu worse than Urdu script, and that Belebele's Roman Urdu split is not a faithful transliteration. That matters if we reuse it.

### Cited Findings
- **Script-bias audit of LLM judges on Urdu** (LUMS student project with a short paper, not peer-reviewed). Nine open-weight judges scored the same Belebele answers rendered in Urdu script, Roman Urdu, English and code-mixed form. Every capable judge scored Roman Urdu lower than Urdu script in every round, by about 0.55–1.26 on a 10-point scale. Qwen judges preferred the Roman Urdu answer in only 8–25% of pairwise comparisons. Larger models did not shrink the penalty. Transliterating to Urdu script first was the best mitigation but did not fully close the gap. About 9 of 20 checked Belebele Roman Urdu options were "reworded rather than transliterated". **[supports]** This motivates our script comparison and warns us against using LLM judges uncritically, and against Belebele's Roman Urdu split as a parallel source. — [GitHub: Script-Bias-Audit-for-LLM-Judges-Urdu](https://github.com/Saifix/Script-Bias-Audit-for-LLM-Judges-Urdu-) (README fetched)
- **An Empirical Study of Roman Urdu across English, Mixed, …**, AbjadNLP 2026 workshop (ACL Anthology 2026.abjadnlp-1.37). Title only from search; contents not read. — [ACL Anthology PDF](https://aclanthology.org/2026.abjadnlp-1.37.pdf)
- **Low-Resource Transliteration for Roman-Urdu and …**, LoResMT 2025. The snippet says Urdu↔Roman Urdu transliteration "remains underexplored". — [ACL Anthology 2025.loresmt-1.13](https://aclanthology.org/2025.loresmt-1.13.pdf)
- **Unseen Harm: Measuring Cross-Script Safety Inconsistency**, arXiv 2608.24191. Latin-script transliteration narrows the cross-script safety gap compared with Nastaliq, by the authors' account on a limited base. Abstract not fetched. **[supports]** Script changes model behaviour beyond accuracy. — [arXiv 2608.24191](https://arxiv.org/pdf/2608.24191) (snippet)
- Older Roman Urdu resources such as transfer learning for Roman Urdu (arXiv 2102.10958) and Roman-Urdu→Urdu transliteration (arXiv 2109.14197) are pre-LLM baselines. — [arXiv 2102.10958](https://arxiv.org/pdf/2102.10958); [arXiv 2109.14197](https://arxiv.org/pdf/2109.14197)

### Inferences
- If we build Roman Urdu items by transliterating Urdu items, we need human-verified transliteration. Machine or Belebele-style "reworded" versions confound script with content, which is exactly the variable we want to isolate.
- If tool-call correctness is scored with an LLM judge, the audit above suggests Roman Urdu would be penalised unfairly. Execution-based or AST-based scoring, as in BFCL, avoids this and should be our design argument.

### Gaps
- I did not verify the Hugging Face dataset `Muhammad-Ahmad/roman-urdu-dataset`, nor the Roman Urdu sentiment and hate-speech sets (e.g. RUHSOLD, Roman Urdu sentiment corpora). They need a separate search.
- No peer-reviewed paper found here measures LLM task accuracy on matched Urdu-script and Roman Urdu items outside MT and judging.

## A3. Hindi–Urdu as one language in two scripts; romanization and transliteration effects

### Takeaway
Romanization research (RomanSetu, Script Gap) and multi-script work (PuMVR on Punjabi) show large script-induced gaps. I found **no LLM paper that uses Hindi (Devanagari) and Urdu (Nastaliq) plus Roman Hindustani as a controlled triad** to separate language, script and resource level. That design is still open for us.

### Cited Findings
- **RomanSetu** (Husain et al., AI4Bharat), ACL 2024 (2024.acl-long.833), arXiv 2401.14280. Continued pretraining and instruction tuning of Llama 2 on romanized text (generated with IndicXlit) cut token fertility by 2–4x. It matched or beat native script on NLU, NLG and MT, and romanized embeddings aligned more closely with English. **[supports / differentiates]** Romanization can help, which means Roman Urdu is not necessarily the weaker condition, and our benchmark can test that for tool use. — [ACL Anthology](https://aclanthology.org/2024.acl-long.833/); [arXiv 2401.14280](https://arxiv.org/abs/2401.14280)
- **RomanLens: Latent Romanization and its role in Multilinguality in LLMs**, arXiv 2502.07424. Intermediate layers represent non-Latin-script languages in romanized form. **[supports]** This offers a mechanism for script effects. — [arXiv 2502.07424](https://arxiv.org/html/2502.07424v1) (title and snippet only)
- **Script Gap: Evaluating LLM Triage on Indian Languages in Native vs Romanized Scripts in a Real World Setting**, arXiv 2512.10780. Across 5 models, romanized weighted-F1 trailed native script by 5.4 pp on average. The authors attribute the gap to orthography rather than other confounders. For Hindi the gap is small (one model: 84.8% native vs 81.6% Roman), and it is larger for Kannada and Telugu. **[supports]** This is the closest methodological precedent for a native-vs-Roman comparison, but it is classification, not tool use, and it does not cover Urdu. — [arXiv 2512.10780](https://arxiv.org/html/2512.10780v1) (snippet)
- **Beyond 'One Language, One Script': PuMVR** (Singh, Pawar, Reddiboina), C3NLP workshop at ACL 2026, arXiv 2606.20770. 375 image-reasoning tasks in Punjabi Gurmukhi, Shahmukhi (Perso-Arabic) and Roman script, across 10 VLMs. Accuracy deltas reach 16% across scripts, Script Consistency Rate falls as low as 24.8%, and chain-of-thought diverges by script. Hindi-Urdu is named as motivation but not evaluated. **[threatens partially / supports]** It is the closest "same language, multiple scripts" design (Gurmukhi vs Shahmukhi is analogous to Devanagari vs Nastaliq) and gives us an SCR-style metric to borrow. — [arXiv 2606.20770](https://arxiv.org/abs/2606.20770) (abstract fetched)
- **Modeling Romanized Hindi and Bengali**, arXiv 2511.22769. Builds romanized datasets and integrates them into multilingual LLMs. — [arXiv 2511.22769](https://arxiv.org/pdf/2511.22769) (title only)
- Pre-LLM precedent: **"A House United: Bridging the Script and Lexical Barrier between Hindi and Urdu"** (COLING 2016). Converting Urdu to Devanagari improved POS tagging, chunking and parsing over Perso-Arabic. Hindi and Urdu are treated as separate in NLP mainly because of script and literary vocabulary. **[supports]** This is the classic citation for the "one language, two scripts" framing. — [ACL Anthology C16-1039](https://aclanthology.org/C16-1039.pdf)
- Linguistic framing: King (2001), "The poisonous potency of script: Hindi and Urdu". The two are variants of one language with extreme digraphia, but they also differ in vocabulary and register. **[caveat]** Hindi and Urdu are not perfectly parallel, so a controlled triad must hold vocabulary fixed, using colloquial Hindustani, or measure vocabulary divergence explicitly. — [King 2001 PDF](https://languagelog.ldc.upenn.edu/myl/llog/King2001.pdf)

### Inferences
- A three-way design (Hindi-Devanagari, Urdu-Nastaliq, Roman Hindustani, with the same colloquial items) would separate script from language, as in COLING 2016 and PuMVR. Adding formal Sanskritised Hindi and Persianised Urdu variants would separate vocabulary and register. Hindi's much larger web presence makes it the "resource level" lever.
- The RomanSetu result (romanization can help) against Script Gap and the judge audit (romanization hurts) is a live tension that our paper can resolve for tool use.

### Gaps
- I did not search IndicXlit / Aksharantar directly (Madhani et al., arXiv 2205.03018, from prior knowledge, not re-verified this session).
- I did not check whether Script Gap's annotated Hindi data includes Urdu-script items.

## A4. Urdu or Roman Urdu tool-use / function-calling benchmarks; Indic agent benchmarks

### Takeaway
I found **no peer-reviewed Urdu or Roman Urdu tool-use or function-calling benchmark**. Multilingual tool-calling work exists (MLCL "Lost in Execution": Chinese, Hindi, Igbo; MASSIVE-Agents in 52 languages; Ticket-Bench; BenchMAX tool track), and some broad multilingual sets may include Urdu as one language among many. The only Urdu-specific agent harness found is an unreviewed hobby project. The novelty claim looks defensible but must be worded carefully ("first dedicated Urdu / Roman Urdu …").

### Cited Findings
- **Lost in Execution: On the Multilingual Robustness of Tool Calling in LLMs** (Luo, Kutralingam, Okoani, Xu, Wei, Hu), ACL 2026, arXiv 2601.05366. Introduces the MLCL diagnostic benchmark, built on BFCL v4, covering Chinese, Hindi and Igbo. **No Urdu.** Many failures happen even when intent and tool choice are right. The dominant error is "parameter value language mismatch": models emit argument values in the user's language instead of a language-invariant form. Inference-time fixes reduce errors but never recover English-level performance. **[closest prior work / differentiates]** It covers Hindi but not Urdu or Roman script, so it cannot separate script from language. Its failure taxonomy is directly reusable, since Roman vs Nastaliq argument values are a natural extension. — [arXiv 2601.05366](https://arxiv.org/abs/2601.05366) (abstract fetched)
- **MASSIVE-Agents: A Benchmark for Multilingual Function-Calling in 52 Languages** (Amazon Science). Reformats the MASSIVE intent dataset into BFCL-style function calls. **[threatens]** The original MASSIVE includes ur-PK and hi-IN, so MASSIVE-Agents very likely contains Urdu-script items, and possibly Hindi. I could not confirm this because the PDF returned 404. Even so, it is translated from English, single-turn, Urdu script only, with no Roman Urdu, and not Urdu-focused. We must cite it and differentiate on these points. — [Amazon Science PDF (404 at fetch time)](https://assets.amazon.science/91/54/8aa885d04ccbb58f9b16da17f632/scipub-approval152129-35517880-massiveagents-a-benchmark-for-multilingual-functioncalling-in-52-languages.pdf)
- **Ticket-Bench: A Kickoff for Multilingual and Regionalized Agent Evaluation**, arXiv 2509.14477. Function calling for soccer-ticket purchasing across languages; Urdu coverage unverified. **[differentiates]** — [arXiv 2509.14477](https://arxiv.org/pdf/2509.14477) (snippet)
- **BharatToolBench** (blog post, not peer-reviewed). Railway ticket booking in 5 languages, 4 of them Indian. Tool *selection* is the main failure. — [Substack](https://phantomgrad.substack.com/p/bharattoolbench-railway-ticket-booking)
- Search snippets also mention **BenchMAX**, which has a tool-use track translated from Nexus, and **EKA-EVAL**, an Indic evaluation framework with a tool-use category. Neither was verified for Urdu.
- Localised tool-agent benchmarks are spreading: **J-tau** (Japanese τ-bench, arXiv 2610.19638) and, per the snippet, SEATauBench for Southeast Asia. **[supports]** This trend lets us frame ours as "the τ-bench / BFCL localisation for Urdu". — [arXiv 2610.19638](https://arxiv.org/pdf/2610.19638)
- A **Sindhi-AgentBench** harness covering Sindhi, Roman Sindhi, Urdu and English with mock environments is described only in a Medium post and could not be verified. — [Medium post](https://faheemkhaskheli9.medium.com/the-tool-call-was-correct-the-ai-agent-was-still-wrong-dd3235349796)
- **Tokenizer cost.** "The Tokenizer Tax" (arXiv 2607.24276) puts Perso-Arabic scripts, including Urdu, at about 3.4x English word fertility on cl100k_base, against 1.3–1.6x for Latin-script European languages. XLM-R tokenizes Urdu and Hindi at near parity, so the cost comes from tokenizer training data rather than script. UrduLM (arXiv 2601.17664) reports 2–3x tokens per Urdu word and about 2.8x on Llama 3.2. A curriculum study measured GPT-4o Urdu fertility at 1.59 against about 1.25–1.31 for English, making Urdu explanations 22.8% more expensive. A blog measured 5.39x (GPT-2), 3.73x (Mistral v0.3) and 2.72x (Qwen2.5). **[supports]** These figures support reporting tokens per call and context use per script in our benchmark. RomanSetu also suggests Roman Urdu may be much cheaper. — [arXiv 2607.24276](https://arxiv.org/html/2607.24276v1); [arXiv 2601.17664](https://arxiv.org/html/2601.17664v1); [NHSJS 2026](https://nhsjs.com/2026/where-language-models-fail-urdu-medium-students-a-curriculum-anchored-evaluation-of-science-and-mathematics-explanations/); [dev.to blog](https://dev.to/abdul_raufghulamnabi_65/what-an-urdu-sentence-costs-in-tokens-1mk6)

### Inferences
- The strongest differentiators are: native-authored rather than translated items; Roman Urdu included; a matched Hindi/Urdu/Roman triad; multi-turn and abstention cases; and execution-based scoring that is immune to judge script bias.
- MLCL's "parameter value language mismatch" should be measured three ways for Roman vs Nastaliq vs Devanagari, e.g. a city argument given as "Lahore", "لاہور" or "लाहौर".

### Gaps
- I could not confirm whether MASSIVE-Agents contains ur-PK and hi-IN or report its per-language scores. **Resolving this is high-priority.**
- I did not check BFCL multilingual extensions, BenchMAX, MMLU-ProX-style multilingual agent suites, or τ²-bench localisations for Urdu.
- The Indic tool-use offerings from AI4Bharat and Sarvam were not checked.

## B1. LLM agricultural advisory systems and their evaluation

### Takeaway
Deployed farmer chatbots (Farmer.Chat, KissanAI, AIEP/Gates-funded tools) are evaluated mostly with golden Q&A sets, LLM-as-judge and agronomist review. The field openly flags pesticide hallucination as the main safety risk and favours grounding plus human-in-the-loop over "claim-locked" constrained generation. No offline on-device agent with a rule engine has been evaluated in the literature found.

### Cited Findings
- **Farmer.Chat: Scaling AI-Powered Agricultural Services for Smallholder Farmers** (Digital Green), arXiv 2409.08916. A RAG chatbot with 71% average context precision on 1,000+ queries, deployed to 15,000+ farmers and 300,000+ queries. **[differentiates]** Cloud-based RAG. — [arXiv 2409.08916](https://arxiv.org/html/2409.08916v2)
- **Fine-Tuning and Evaluating Conversational AI for Agricultural Advisory**, arXiv 2603.03294 (Digital Green line). Introduces DG-Eval: LLM-as-judge on 6 dimensions scored 1–5, including safety and credibility, plus a side-by-side human evaluation platform. Expert reviewers mark errors and write corrections. A "red-line" category covers recommending banned pesticides or omitting safety instructions. The production system has served 1.5M+ queries in 4 countries. **[supports]** Its red-line category is reusable as a safety metric for our claim-locked vs audit-and-rewrite comparison. — [arXiv 2603.03294](https://arxiv.org/html/2603.03294v2) (snippet)
- **Building AI-based advisory services for smallholder farmers: Technical learnings from the AIEP Initiative**, arXiv 2601.11537. A "Golden Q&A" set combining automated metrics, LLM-as-judge and agronomist ratings. The authors say human evaluation and user studies are still needed. — [arXiv 2601.11537](https://arxiv.org/pdf/2601.11537)
- **Gates Foundation / GIZ / CLEAR Global (2025), "Disrupting agricultural advisory utilizing generative AI".** Covers KissanAI as a multimodal agricultural LLM reaching 120k+ farmers, with a survey of 800+ farmers giving NPS 60 and noted gaps in local-language coverage. — [BMZ Digital PDF](https://www.bmz-digital.global/wp-content/uploads/2025/12/Gates-Foundation-GIZ-and-CLEAR-Global-2025.-Disrupting-agricultrual-advisory-utilizing-generative-AI.pdf) (snippet)
- **Gooey.ai / Gates comparison.** LLMs including Gemini 3, GPT-5.2, KissanAI, Llama-4 Maverick, Sarvam, GPT-4o and AgriLLM (Qwen-3) were compared on expert-validated *English* farmer Q&A. No numbers in the excerpt. **[supports]** It shows a gap: no Urdu evaluation. — [gooey.ai/agriculture](https://gooey.ai/agriculture)
- **Pezego-HITL**, a policy-grounded LLM for agricultural extension in Ghana, arXiv 2607.13934. Advice is grounded in registered pesticide active ingredients and crop stage, and agronomists audit the output. Extension officers found AI mistakes or local pesticide-guideline mismatches in nearly half of cases. An LLM-as-judge calibrated to agronomist decisions scores policy compliance and helpfulness. **[closest design neighbour / differentiates]** Its human-in-the-loop policy grounding compares with our rule-engine claim-locking, but it is cloud-based and English-oriented. — [arXiv 2607.13934](https://arxiv.org/html/2607.13934)
- **AgriRegion: Region-Aware Retrieval for High-Fidelity Agricultural Advice**, arXiv 2512.10114. Reports a self-measured 10–20% hallucination reduction on its own 160-question benchmark. — [arXiv 2512.10114](https://arxiv.org/html/2512.10114v1)
- Manifund project on AI safety in agricultural LLMs. Its field chatbot misunderstood local language, gave unsafe pesticide advice, and failed to communicate uncertainty. Non-peer-reviewed. **[supports]** This motivates abstention and claim-locking. — [Manifund](https://manifund.org/projects/ai-safety-in-agricultural-llms)
- A GeoAI review (Frontiers in Remote Sensing 2026) recommends mandatory expert validation gates for pesticide dosage, fertiliser and sowing-date advice, and proposes fewer than 5 errors per 100 queries. That threshold is a proposal, not a validated standard. — [Frontiers](https://www.frontiersin.org/journals/remote-sensing/articles/10.3389/frsen.2026.1839369/full)
- **Vision / multimodal agricultural benchmarks.** AgroBench (Shinoda et al., ICCV 2025, arXiv 2507.20519) covers 203 crops and 682 disease categories, and open VLMs are near random on weed ID. AgEval (Arshad et al., WACV 2025) is a plant-stress phenotyping benchmark for VLMs. AgriBench (Zhou & Ryo, ECCV 2024 workshops) is a hierarchical MLLM benchmark. AgroCoT (arXiv 2511.23253) is a chain-of-thought benchmark. "Hallucination Behavior in Multimodal LLMs Across Agricultural Image Interpretation" is arXiv 2605.27595. **[differentiates]** These score perception and QA, not end-to-end advice from a measured severity. — [arXiv 2507.20519](https://arxiv.org/abs/2507.20519); [WACV 2025 AgEval](https://www.openaccess.thecvf.com/content/WACV2025/papers/Arshad_Leveraging_Vision_Language_Models_for_Specialized_Agricultural_Tasks_WACV_2025_paper.pdf); [arXiv 2511.23253](https://arxiv.org/pdf/2511.23253); [arXiv 2605.27595](https://arxiv.org/pdf/2605.27595); [Inf. Fusion survey on multimodal LMs in agriculture](https://www.sciencedirect.com/science/article/pii/S1566253525011042)

### Inferences
- The Pezego-HITL and DG-Eval designs show the field values expert-checked safety. Our "claim-locked" condition, where answers may only assert facts emitted by the rule engine or knowledge base, is an *automatic* substitute for human review. That suits an offline setting with no extension officer in the loop, and it is a clear contribution angle.
- No Urdu-language evaluation of farmer advisors was found in peer-reviewed literature.

### Gaps
- I did not search ShizishanGPT, AgroGPT, Dhenu (KissanAI), or AgXQA, and no AgXQA hits came up. From prior knowledge, not re-verified this session: ShizishanGPT is arXiv 2409.13537 and AgroGPT is arXiv 2410.08405 (WACV 2025). These need verification.
- Published numeric results of the Gates/Gooey LLM comparison were not found.

## B2. Pakistan / Urdu farm advisors, on-device and offline advisors, wheat rust

### Takeaway
Pakistan has many Urdu farm-advice apps and bots (Telenor voice bot, KissanBot, Khaity, Fasal-1B, which is Gemma-3-12B fine-tuned) but no peer-reviewed evaluation of any of them. Offline phone advisors exist only as GitHub prototypes (Llama 3.2 1B, SmolLM2). Wheat-rust severity apps exist without LLMs, and one edge system adds an LLM. **No source combines phone-measured rust severity, an on-device LLM agent and a rule engine, evaluated in English and Urdu.** That is our paper's gap.

### Cited Findings
- **Telenor Pakistan AI agriculture voice bot** (commercial). Market rates, weather-based crop advice and livestock guidance for farmers with literacy and connectivity barriers. — [Arab News](https://www.arabnews.com/node/2641002/pakistan)
- **Fasal-1B-Pak-Agri** (KhetLink, Hugging Face). Gemma-3-12B fine-tuned on about 2,857 instructions in Urdu, Punjabi, Sindhi, Pashto and Saraiki, covering crop advisory and pest management, wheat included. Training is listed as in progress. **[threatens slightly / differentiates]** It is a Gemma-based Pakistani agri model, but 12B is too large for a phone, it is not tool-using, and it is unevaluated. — [HF dataset](https://huggingface.co/datasets/KhetLink/Fasal-1B-Pak-Agri)
- **Khaak-Zar** (GitHub). Officers supervise AI advice sent to farmers on WhatsApp in Urdu, Roman Urdu or English, and review risky answers. Fertiliser reminders follow wheat, rice and cotton growth stages. — [GitHub](https://github.com/hashamtanveer-41/Khaak-Zar)
- **KissanBot** (Lakson / Concave Agri). An Urdu text and speech chatbot grounded in provincial agriculture websites. The listing is about 2 years old. — [Concave Agri](https://concaveagri.com/kissanbot-leading-ai-in-agriculture-for-smart-farming-solutions/)
- An Oct 2026 blog lists Pakistani farmer AI apps: Khaity (7 languages, crop doctor) and BaKhabar Kissan (500k+ downloads). Not independently verified. — [Haq's Musings](http://www.riazhaq.com/2026/10/ai-revolution-in-pakistan-multiple-ai.html)
- **On-device prototypes**, all unverified GitHub projects:
  - Bharat-AI-Crop-Assistant: a TFLite disease classifier passes its result to Llama 3.2 1B through ExecuTorch, fully offline.
  - AgriEdge-AI: SmolLM2-360M Q4 running in llama.cpp.
  - IlaiNalam: Llama 3.2 1B on phone, answering in the farmer's language.
  - [Bharat-AI-Crop-Assistant](https://github.com/notayansharma-glitch/Bharat-AI-Crop-Assistant); [AgriEdge-AI](https://github.com/VedantJadhav701/AgriEdge-AI); [ilainalam](https://github.com/meranjith28/ilainalam-ps1)
- **PlantVLM-Edge**, arXiv 2611.03557. Quantised Qwen3-VL-2B running offline on a Jetson AGX Orin, not a phone, with no on-device ASR. **[differentiates]** — [arXiv 2611.03557](https://arxiv.org/pdf/2611.03557)
- **An Intelligent Diagnosis and Advisory System for Wheat Stripe Rust** (ASABE 2026). A YOLO-based segmenter feeds a six-level severity grader (WheatSeverityNet, 83.38% accuracy) at 4.59 FPS on a Raspberry Pi 5 handheld, and an LLM module produces management recommendations. **[closest prior system / threatens partially]** It joins severity and LLM advice on edge hardware, but it targets Raspberry Pi rather than phones, and in the snippet seen it has no rule engine, no claim-locking and no Urdu. — [ASABE eLibrary](https://elibrary.asabe.org/abstract.asp?aid=55949&redir=&redirType=&t=1) (abstract snippet only)
- **StripeRust-Pocket** (Plant Phenomics 2024). An offline mobile deep-learning app for stripe-rust severity, with no LLM. **[supports]** It supports the feasibility of the phone-measured severity front end. — [Plant Phenomics](https://spj.science.org/doi/10.34133/plantphenomics.0201); [PMC](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC11265802/)
- EfficientNet-CBAM wheat-rust severity in 3 levels. — [PMC12141245](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC12141245/)
- **PhenoNEST** (arXiv 2607.03245). Neuro-symbolic: VLM proposals are checked against a Wheat Trait Ontology. Overall accuracy is 74.47%, with leaf-rust recall at 72%. **[supports]** It is precedent for symbolic checking of model claims in the wheat domain. — [arXiv 2607.03245](https://arxiv.org/pdf/2607.03245)
- A GitHub "field-robust wheat disease severity from phone photos" project includes a decision flip rate and abstention. High severity is underestimated and healthy leaves are sometimes flagged. Single rater, not peer-reviewed. — [GitHub](https://github.com/adrijas7274/wheat-disease-severity)

### Inferences
- Positioning for paper B: (i) the first evaluated *on-phone* LLM agent for wheat rust; (ii) tool-grounded through a rule engine, knowledge base and weather tools; (iii) a controlled comparison of claim-locked vs audit-and-rewrite vs prompting, which no ag paper found does; (iv) Urdu alongside English. The ASABE system and Pezego-HITL are the two must-cite neighbours.
- Likely venues, from where the neighbours appear:
  - Plant Phenomics / ASABE for severity work.
  - arXiv cs.CL with ACL workshops (C3NLP, AbjadNLP, LoResMT) for language work.
  - Computers and Electronics in Agriculture / Smart Agricultural Technology for applied systems; the Information Fusion survey above is Elsevier.
  - ACM COMPASS / AAAI AI for Social Impact for deployment-focused papers.
  - The ICT4D framing suits COMPASS or KDD ADS.

### Gaps
- I did not verify specific 2025–2026 papers at COMPASS, AAAI AISI, KDD ADS or NeurIPS/ICLR workshops (e.g. CCAI, AI4Good) on farm advisors; venue suitability above is inference.
- No African low-resource-language farmer chatbot evaluations were found beyond Ghana's Pezego-HITL; Digital Green covers Kenya, Ethiopia and Nigeria per its papers, but per-language results were not checked.
- No source on Gemma (3n / 4) specifically deployed on-phone for agriculture was found.
- Full text of the ASABE wheat stripe rust paper was not accessible, so its LLM details (model, grounding, language) are unknown.
