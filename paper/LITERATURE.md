# Literature review: grounded, on-device crop advisories

*Updated 5 Dec 2026.*

**How this was checked:**
- Every arXiv entry was confirmed against the arXiv API: title, date, authors and abstract. The abstracts are saved in `paper/lit/abstracts.txt`.
- **Read in full:** The Vocabulary Tax, Pezego-HITL, DG-EVAL and Provenance Before Prose (the four closest to us).
- **Read from the abstract:** everything else in the tables. Entries marked *(search summary)* were seen only in a search result; read them before citing.
- The team's PDFs in `Literature/` are listed where relevant.

## 1. The gap in one paragraph

Grounded agricultural advisory has moved fast in 2026, but along three separate lines:
- **Cloud advisory systems:** Farmer.Chat and DG-EVAL, AIEP, Pezego-HITL and Agri-SAGE. They ground a large hosted LLM in curated facts, policy databases or crop simulators.
- **Phone apps for disease diagnosis:** StripeRust-Pocket, GranoScan and SpotChecker. They measure disease from a photo and stop there.
- **Grounded report generation outside agriculture:** ADRE and ERIA for EEG, Provenance Before Prose for statistics. These fix the evidence before the prose is written.

No published system combines them: a leaf photo measured by specialist models, an evidence document with provenance, and a decision fixed by agronomic rules before a small on-device model writes the advice, offline, in Urdu. Nor does any study measure what each of those pieces buys in safety and correctness against an expert. That is our paper.

## 2. Agricultural advisory with LLMs

| Work | What it does | What it means for us |
|---|---|---|
| **Farmer.Chat** (Singh et al., arXiv 2409.08916, 2024) | RAG chatbot over extension documents; 15,000+ farmers in four countries | The deployed reference point; cloud, text in, text out |
| **DG-EVAL** (Singh et al., arXiv 2603.03294, Feb 2026) | Separates facts from delivery: LoRA on expert "Golden Facts", then a "stitching" layer for tone and safety. DG-EVAL checks atomic facts against expert ground truth (recall, precision, contradictions); fine-tuning lifts recall from 26.2 to 50.3%. Bihar | **Adopt their metric:** atomic-fact precision, recall and contradiction against our agronomist's advisories, instead of BLEU/ROUGE as the headline. Their facts are retrieved; ours are *decided* by rules from a measurement |
| **AIEP technical learnings** (Collis et al., arXiv 2601.11537, Nov 2025) | Five advisory MVPs in Kenya and Bihar; 800-farmer study. Main problems: latency (<5 s hard), low-resource language, cost of curating the corpus | Motivates offline, on-device use and our curated, cited knowledge base |
| **Pezego-HITL** (Li et al., arXiv 2607.13934, Jul 2026) | Ghana pest management. SQL-grounded retrieval over pesticide registrations, a post-hoc constraint audit (registration, growth stage, dose), critique loops, a cache of expert-verified cases, extension officers in the loop. P-EVAL: Policy Alignment Rate, Agronomic Utility Rate, supervision effort; LLM judge checked against experts (κ 0.77 on 135 reports); 1,240 simulated cases; gpt-5.4-nano and a 9B local model | **Closest competitor.** Differences: (1) they *audit* a free draft after it is written, we *lock* the decision before generation; (2) cloud vs on-device 2B; (3) text query vs measured photo; (4) human review of every answer vs a farmer alone. **Adopt:** judge calibration against the expert, and a policy-alignment-style safety rate. **Add their design as a variant** (generate, audit, rewrite) |
| **Agri-SAGE** (Balasubramaniam et al., arXiv 2607.00454, Jul 2026) | Multi-agent advisory checked against APSIM crop simulation; 10-year retrospective | Another "external checker" design; for long-horizon planning, not in-season disease |
| **Synthetic multilingual agricultural QA** (Kaur et al., arXiv 2507.16974, 2025) | Fine-tuning on English/Hindi/Punjabi synthetic QA. BLEU/ROUGE/BERTScore were inconsistent; LLM judges agreed with humans on consensus labels but missed "partially correct" | Evidence that overlap metrics are not enough in this domain |
| **CottonBot**, **ChatCEA**, **AgroLLM**, **AgriSentinel**; GenAI-in-extension systematic review (preprints 202605.0864) | Crop-specific RAG/agent assistants; review of generative AI in extension | In `Literature/`. Related systems; none on-device with a deterministic decision layer |

## 3. Keeping generated advice safe: audit, constrain or lock

| Work | Control point | Relevance |
|---|---|---|
| **Provenance Before Prose** (Fan et al., arXiv 2608.25336, Aug 2026) | **Claim-locked reporting.** Each claim's source, numbers, direction and allowed strength are fixed before the LLM writes connecting prose. A deterministic template still left the model choosing which numbers to show: only 61.1% stable across seeds. Cross-run reproducibility used as a stress test | Our rule engine is a claim builder for crop protection. **Change the design:** the app's current prompt control ("repeat the decision and dose exactly") is at the *text level*, which they show is weaker. Add a claim-locked variant, and **adopt** cross-run reproducibility |
| **DoseBench** (Kousar et al., arXiv 2606.04262, Jun 2026) | Over-the-counter dosing questions: 44.8 to 62.2% accuracy; similar accuracy can hide very different rates of approving unsafe doses | The analogue for spray decisions. Report *false spray approvals* (spray when the expert says no) separately from accuracy |
| Pezego-HITL (above) | Audit after writing + critique loops | Our post-hoc-audit variant |
| **Neuro-symbolic decision support** (e.g., proof-carrying legal reasoning, MDPI BDCC 10(9) 295, 2026, *(search summary)*) | LLM extracts the facts, a symbolic engine concludes | The same split as ours; cite as design precedent |

## 4. Agentic, evidence-grounded report generation (the method lineage)

| Work | Relevance |
|---|---|
| **ADRE** (Masood, Moetesum, Malik, Shafait, Khan. *Agentic Document Reasoning for Evidence-Grounded Clinical Report Generation*. ICDAR 2026, Vienna, LNCS, Springer, pp. 212–228; proceedings volume doi 10.1007/978-3-032-36042-7) | Our template: findings document with provenance, hybrid retrieval, agentic gap loop, dual-stage generation, six-variant ablation. Reports BERTScore 0.8723 and METEOR 0.22, and fewer unsupported claims than non-agentic RAG. Same lab (NUST SEECS) |
| **ERIA** (Sameh et al., arXiv 2611.01394, Nov 2026) | EEG reporting agent: a local 27B controller orchestrating learned and deterministic tools. Its natural-language policy is optimised with GEPA on expert reports, keeping weights, tools and safety constraints fixed. A newer competitor to ADRE in the same niche; its "fixed tools and constraints, optimise only the policy text" idea fits a phone model we cannot retrain |
| **EEGAgent** (arXiv 2511.09947), RAG EEG reporting (arXiv 2602.14170) | Earlier EEG agents *(search summary)* |
| **Evidence tracing and execution provenance survey** (Wang et al., arXiv 2606.04990, Jun 2026) | A vocabulary for our provenance claims: separating evidence that supports a conclusion from execution that merely influenced it |

## 5. Seeing the disease: specialist models against vision-language models

| Work | Finding | Relevance |
|---|---|---|
| **StripeRust-Pocket** (Plant Phenomics 2024; in `Literature/`) | Offline Android app; two-stage DeepLabV3+ (leaf, then lesion); severity = lesion pixels / leaf pixels; checked against 3 experts on 100 leaves | The right comparison for our severity. Our app's patch share is *not* a leaf-area ratio (19% vs 1.4% on NWRD). **Adopt their leaf-area definition** for E2 and their 3-expert comparison design |
| **GranoScan**, **field-level wheat disease on constrained devices**, **co-salient wheat rust segmentation**, **wheat rust VQA** (Nanavaty et al., Sci. Rep. 2024) | All in `Literature/` | Related work for the vision section |
| **Multi-agent VLM debate for zero-shot crop disease** (Frontiers Plant Sci. 2026, PMC13503582, *(search summary)*) | On CDDM, GPT-4.1 gets 0.44 disease accuracy zero-shot; Claude-Sonnet 0.19 combined; varies widely by crop | Frontier VLMs are poor at fine-grained diagnosis, so a 2B VLM should not decide the disease |
| **SAGE** (Arshad et al., arXiv 2605.09768, May 2026) | 839K images, 1,251 diseases; symptom descriptions with verbatim source quotes; a training-free visual reasoning agent | Shows grounding a VLM in cited symptom text; our cited knowledge base plays the same role |
| **Agri-CPJ** (Zhang et al., arXiv 2604.23701, Apr 2026) | Write a structured description of the leaf first, then diagnose; describing first adds +22.7 points on CDDMBench. VLMs "hallucinate species names" | Supports using Gemma's vision to *describe*, not to decide |
| **LeafNet/LeafBench** (arXiv 2602.13662), **AgMMU** (arXiv 2504.10568), **MIRAGE** (arXiv 2506.20100), **in-the-wild disease benchmark** (arXiv 2408.03120), **PlantExpertVQA** (Sci. Data 2026, *(search summary)*) | Agricultural VLM benchmarks: lab-to-field gaps, expert-sourced questions | Where a "Gemma vision alone" result sits; AgMMU and MIRAGE draw on real extension dialogues |
| **ChickVLM**, **SMART** (multimodal RAG for plant disease), **SpotChecker**, **PlantCareNet** | In `Literature/` | Multimodal diagnosis with LLM explanation |

## 6. Small models on phones: RAG, tools, reliability

| Work | Finding | Relevance |
|---|---|---|
| **Gemma 4 Technical Report** (arXiv 2607.02770, Jul 2026) | E2B: 2.3B effective / 5.1B total, per-layer embeddings, thinking mode, vision and audio | Our model; cite for architecture |
| **Less Is More** (Oliveira, arXiv 2604.24636, Apr 2026) | Gemma 4 E2B and Qwen3 0.6B in a production Android app: malformed structured output and UI-blocking latency; works once the LLM's task is narrowed | Practitioner evidence for our design: the model writes words, the rules decide |
| **Pocket RAG** (Kang et al., arXiv 2602.13229, Jan 2026) | Offline Android RAG for first aid; hybrid retrieval; 94.5% accuracy; 14.2 s to 3.7 s | Nearest on-device RAG analogue; also uses hybrid retrieval, consistent with our E1 |
| **MobileRAG** (arXiv 2507.01079; in `Literature/`), **SmartRAG** (arXiv 2607.14661), **NPU RAG** (arXiv 2606.11257) | On-device RAG efficiency | Related work for E5 (cost on the phone) |
| **TinyLLM** (arXiv 2511.22138), **Beyond Fluent Generation** (arXiv 2609.07370), **per-call-site SLM evaluation** (arXiv 2610.09021), **PA-Tool** (arXiv 2510.07248), **IFFC** (arXiv 2608.22472), **Bitter Lesson of Tool Calling** (arXiv 2608.06370) | Sub-4B models are unreliable at multi-turn tool calling (e.g., Qwen3-4B multi-turn 35%); tool names matched to the model help; difficulty varies by call site | Measure tool-call validity per tool, not only end answers. Our 3-round, 3-call budget and a forced first call to the rule tool are justified here |

## 7. Shrinking the model: vocabulary trimming

| Work | Finding | Relevance |
|---|---|---|
| **Vocabulary trimming** (Ushio et al., arXiv 2305.15020, 2023) | Drop vocabulary unused by the target language; about 50% of the vocabulary is enough, no retraining | Origin of the method |
| **Low-resource encoder compression** (Gurgurov et al., arXiv 2505.16956, 2025) | Distillation + pruning + vocabulary trimming; 40K tokens per language with no loss | Supports a target of about 40 to 60K |
| **The Vocabulary Tax** (Singkul, arXiv 2611.19913, Nov 2026) | Measures unused vocabulary across 1,244 Hub models. **Gemma 4 E2B pays 1.93 GB** for a two-language deployment. The script rule (keep only the deployment's writing systems) is exact. Frequency trimming breaks BPE unless *merge-closed* (+5.9% rows). A Good-Turing "trim certificate" predicts the change in tokenization from the trimming text alone. Quality: the script rule changes nothing; corpus rules keep 63 to 80% of greedy continuations identical. Open package `ai-model-explorer` | **Method settled: we use theirs.** Our part is applying it to the shipped LiteRT-LM file (per-layer embedder, embedder, decoder output layer) for Urdu + Roman Urdu + English, then measuring what it does on a phone and to the advisories. Their study measures bits per character, not task safety. Our own merge-closure numbers agree with theirs |
| Bogoychev et al. (script/corpus sub-vocabularies), SqueezeBits (Gemma 3 1B, 15 to 21% lower latency) | Cited in the Vocabulary Tax | Expected speed gain from a smaller output layer |

## 8. Urdu

| Work | Relevance |
|---|---|
| **UrduMMLU** (Tabassum et al., arXiv 2606.07167; EMNLP 2026) | 26,389 native Urdu MCQs. Best model 90%; open models trail by 8 to 9 points; humanities drop 25 to 40 points. No free-form generation benchmark exists: our Urdu advisories are a contribution |
| **UrBLiMP** (Findings of ACL 2026), **Alif** (arXiv 2510.09051) | Urdu grammar probes; Urdu instruction model judged by GPT-4o with human-refined prompts |

## 9. How to evaluate

- **Overlap metrics track experts poorly in specialist domains:** agricultural QA (arXiv 2507.16974), French medical QA (arXiv 2603.04033, *(search summary)*). BLEU, ROUGE and BERTScore become secondary metrics, reported for comparison with ADRE.
- **LLM judges need checking against the expert:** Pezego reaches κ 0.77. If judge errors depend on how each agent behaves, corrected rankings are biased (arXiv 2611.30742). So check the judge per variant, not once overall.
- **Atomic facts against expert ground truth** (DG-EVAL) and a **policy/safety alignment rate** (Pezego P-EVAL) are the domain's current standard.

## 10. What this changes in our plan

1. **Primary metrics** (in order):
   - decision correctness against the agronomist, with *false spray approvals* reported separately (as in DoseBench);
   - safety-rule violations (a PAR-like rate);
   - atomic-fact precision, recall and contradiction against her advisory (DG-EVAL);
   - an LLM judge checked against her on dev.
   BLEU, ROUGE, METEOR and BERTScore are secondary.
2. **New variants:**
   - `audit`: free generation, then constraint audit and rewrite (Pezego's design);
   - `claim_locked`: the rules produce locked claims and Gemma writes only connecting prose; the claims are checked afterwards (Provenance Before Prose's design, from a rule engine).
   The paper's central comparison becomes **prompt-level vs post-hoc audit vs claim-locked**, on a 2B on-device model.
3. **Cross-run reproducibility:** 5 seeds per case for the main variants.
4. **Vision:** severity defined as leaf-area ratio (StripeRust-Pocket). Add a "Gemma vision alone / specialist alone / both" findings ablation.
5. **Compression:** cite and use the Vocabulary Tax method; our contribution is the effect on a real phone and on the task.
6. **Positioning:** Pezego-HITL, DG-EVAL and Provenance Before Prose are the three papers a reviewer will name; the introduction must contrast with all three.

## Gaps still to search

- Peer-reviewed numbers on stripe rust losses in Pakistan (news reports only so far).
- Agricultural LLMs in Pakistan specifically.
- Speech input in Urdu (Gemma audio or a separate speech-recognition model) for low-literacy farmers.
- Neuro-symbolic agriculture papers that are peer-reviewed.
