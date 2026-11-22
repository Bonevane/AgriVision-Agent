# Danish: Research Lines

Last updated 22 Nov 2026. Team plan: [WORK_PLAN.md](WORK_PLAN.md).

## At a glance

Lead with **Line 1**: it is the clearest gap, uses only open models, and turns the FYP's on-device problem into a general question. Lines 2–4 reuse the same compression pipeline and can become a second paper or strong FYP chapters. Prior-work checks were done for Lines 1 and 5; Lines 2–4 need a literature search before committing.

| Line | Question | Novelty | Effort | Best venue |
| --- | --- | --- | --- | --- |
| 1. Calibration under compression | Do decision models stay calibrated when quantised? | High: checked, no prior study found | Medium: ~9 weeks, one GPU | Workshop or TMLR; Findings if strong |
| 2. Distilled agents | Does distillation keep tool calling and grounding in small RAG agents? | Unknown: search needed | High | Workshop; applied journal |
| 3. Explanation consistency | Does a compressed model still give the same reasons? | Unknown: search needed | Medium | XAI / trustworthy-ML workshop |
| 4. Phone runtimes | Energy and latency of LLM runtimes on real phones | Low to medium: benchmark studies exist | Low | Systems workshop; FYP chapter |
| 5. Urdu decision benchmark | How do decision models do in Urdu and Roman Urdu? | Medium: one weak prior model | Medium (labelling) | Low-resource NLP workshop, LREC-COLING |

## Line 1: do decision models stay calibrated when compressed? (lead paper)

**Question.** Decision models such as Jev, Kev and Intern-Decision sell calibration: a 0.9 should be right about 90% of the time. They get there with a temperature fitted at full precision, self-distillation, or a classifier head. Does that survive the INT8 / INT4 compression needed to run them cheaply or on a phone?

**Gap.** For chat LLMs, 4-bit quantisation lowers confidence and worsens calibration (Proskurina et al. 2024), and calibration can be partly repaired (Zhong et al. 2025). No study of decision models under compression was found; JEVal tests only full-precision models on servers.

**Research questions**

1. How do accuracy, ECE, Brier and AUROC change under INT8, GPTQ / AWQ INT4 and llama.cpp Q8_0 / Q4_K_M / Q3_K, from 0.3B to 9B?
2. Which calibration route (fitted temperature, self-distillation, classifier head, training-free AnyJev) survives best?
3. Are decision models more or less fragile than a prompted chat model on the same base (Qwen3.5)?
4. Does refitting the temperature on the compressed model with 50–1,000 examples recover calibration?
5. Does compression shift the risk–coverage curve (when the model should abstain)?
6. Latency, RAM and energy on a mid-range Android phone.

**Models:** Kev 0.8B / 4B / 9B, Intern-Decision 0.8B / 2B / 4B, SII-Decision-4B, OpenJev 0.8B / 4B, jev-urdu (322M), AnyJev on Qwen3.5 and Gemma, prompted Qwen3.5. All Apache-2.0 or MIT. Jev's API as the uncompressed reference only; its outputs are never used for training (TypeSafe's terms forbid it).

**Data:** JEVal if released, else its public source datasets; plus ~500 AgriVision spray and grounding decisions as a safety-critical case study.

**Plan:** weeks 1–2 harness + reproduce JEVal numbers for 2–3 models; 3–5 quantise everything, measure; 6 recalibration + abstention; 7 phone runs (llama.cpp); 8–9 write-up, arXiv preprint, submit.

**Either outcome publishes:** "safe to compress, with evidence across 10+ models" or "here is what breaks, and a cheap fix".

**Risks:** being scooped (preprint early); JEVal may not be public; field is three months old, so pin model versions.

## Line 2: does distillation keep tool calling and grounding in small RAG agents?

**Question.** When a 2–3B agent model (Gemma 4 E2B, which calls tools and answers from retrieved facts) is distilled into a sub-1B student, which abilities go first: tool selection, argument filling, staying faithful to retrieved facts, or language quality? And which distillation method (fine-tuning on teacher outputs, logit / KL distillation, on-policy distillation) protects which ability?

**Why it could be new:** most distillation papers report general benchmarks; a breakdown by agent ability for on-device RAG agents may not exist. **Check before committing:** search "distillation tool calling small language model" and "agentic RAG distillation" on arXiv; drop or narrow the line if a close match exists.

**Method:** teacher traces from the `rag_v4` knowledge base (question → tool calls → retrieved facts → answer), English and Urdu; three distillation methods × two or three student sizes; score tool-call accuracy, faithfulness (RAGAS), answer correctness, Urdu quality.

**Effort:** high (GPU time for three methods). **Venue:** efficient-NLP workshop; applied journal.

## Line 3: do compressed models still give the same reasons?

**Question.** After pruning, quantisation or distillation, a model may keep its accuracy but change *why* it answers: different cited facts, different stated reasons. For advice systems, a changed reason with the same answer is a trust problem.

**Measure:** for the same input, compare the full and compressed model on (a) which retrieved facts they cite, (b) agreement of stated reasons, (c) attribution maps for the vision models (do Grad-CAM / attention maps of the INT8 rust classifier match FP32?).

**Why it could be new:** links compression to explanation faithfulness, which the supervisors asked for (XAI). **Check before committing:** search "explanation consistency quantization" and "faithfulness after model compression".

**Effort:** medium; reuses Line 1 and 2 models. **Venue:** XAI or trustworthy-ML workshop; strong FYP chapter on its own.

## Line 4: energy and latency of on-device runtimes on real phones

**Question.** For the same model and quantisation, how do LiteRT-LM, llama.cpp and ONNX Runtime compare on a mid-range Android phone: time to first token, tokens per second, peak RAM, energy per answer, thermal throttling over 20 minutes?

**Honest novelty:** low to medium; on-device LLM benchmark studies already exist. It becomes useful as the measurement backbone for Lines 1–3 and as an FYP chapter, not as a standalone paper.

**Method:** the research build's Benchmark tab already measures memory and power (see `mobile-app/MEMORY_METHODOLOGY.md` and `POWER_METHODOLOGY.md`); extend it to each runtime.

**Effort:** low. **Venue:** systems or mobile-computing workshop if paired with a mid-range-phone angle (most studies use flagship phones).

## Line 5: Urdu decision-model benchmark (optional)

**Question.** How accurate and how well calibrated are decision models on human-written Urdu and Roman Urdu, and how big is the gap between the two scripts?

**Gap.** [jev-urdu](https://huggingface.co/muhammadnoman76/jev-urdu) (322M, mmBERT base) reports ECE 0.000, but its test set comes from the same generator as its training data, and its card says the numbers overstate real accuracy. The [multilingual Jev study](https://arxiv.org/abs/2611.14861) (11 Nov 2026) covers Urdu in only one of four benchmarks and finds Jev accepts more wrong answers in low-resource languages.

**Method:** ~1,000 typed decisions written by native speakers across 4–5 domains (agriculture one of them), each in Urdu script and Roman Urdu; test Jev (evaluation only), Kev, Intern-Decision, jev-urdu, jev-multilingual and prompted chat models.

**Effort:** medium, mostly labelling. **Venue:** low-resource NLP workshop or LREC-COLING. Start only once Line 1 is on track.

## Sources

- [JEVal: General Decision Models, Benchmarking and Insights Beyond Jev](https://arxiv.org/abs/2610.03935)
- [Jev in the Wild](https://arxiv.org/abs/2609.30216)
- [Is Jev a Good Multilingual Judge?](https://arxiv.org/abs/2611.14861)
- [When Quantization Affects Confidence of LLMs (Proskurina et al., NAACL Findings 2024)](https://arxiv.org/abs/2405.00632)
- [Quantized Can Still Be Calibrated (Zhong et al., ACL 2025)](https://aclanthology.org/2025.acl-long.1473)
- [TypeSafe Master Customer Agreement](https://typesafe.ai/legal/mca) (§2.3(b), no distillation from Jev output)
- Models: [Kev](https://github.com/jaredpalmer/kev), [Intern-Decision](https://github.com/InternLM/Intern-Decision), [SII-Decision](https://sii-research.github.io/sii-decision/), [OpenJev](https://huggingface.co/AlexWortega/openjev), [AnyJev](https://github.com/nokia-applied-research/AnyJev), [jev-urdu](https://huggingface.co/muhammadnoman76/jev-urdu)
