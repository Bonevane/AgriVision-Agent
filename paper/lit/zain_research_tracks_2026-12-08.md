# Research tracks for AgriVision Agent

*8 Dec 2026. For the team and supervisors. Compute is assumed unlimited (GPU cluster); data and the wheat season are the real limits.*

## Summary

We read the whole repo and the proposal, and ran three literature passes over 2023–2026 work (plus a final check for recent scoops on the two strongest tracks). Of about 20 starting ideas, eight survive: four that use only the data we have (set A) and four that need new data (set B).

Five of the ideas already in our plans are now taken or crowded, and should not be the lead paper:

- **"Do decision models stay calibrated when compressed?"** (RESEARCH_LINES Line 1). Since we last checked, three papers cover it: [Sirius-Tiamat](https://arxiv.org/abs/2611.26339) (Nov 2026) compresses a one-pass decision encoder and measures decision flips and ECE. [Does Compression Preserve Uncertainty?](https://arxiv.org/abs/2606.01850) benchmarks conformal prediction on 12 compressed LLMs. [Auditing Conformal Prediction under Inference-Time Model Shift](https://arxiv.org/abs/2610.28937) (NeurIPS 2026) shows that quantization breaks conformal coverage.
- **Distilling tool use into small RAG agents** (Line 2). Covered by [Kang et al. 2025](https://arxiv.org/abs/2505.17612), [DGPO](https://arxiv.org/abs/2508.20324) (ACL 2026), [Search, Do not Guess](https://arxiv.org/abs/2604.04651), [SOD](https://arxiv.org/abs/2605.07725) and [ToolOPD](https://arxiv.org/abs/2610.25693). [ACBench](https://arxiv.org/abs/2505.19433) (ICML 2025) covers agents under quantization and pruning.
- **Explanation consistency after compression** (Line 3). Covered by [2601.00282](https://arxiv.org/abs/2601.00282), [2505.13963](https://arxiv.org/abs/2505.13963), [explanation-aware PTQ for medical LLMs](https://arxiv.org/abs/2609.24799) and [pruning attention vs faithfulness](https://arxiv.org/abs/2606.24970).
- **Phone runtime benchmarks** (Line 4). Still low novelty.
- **The Urdu decision-model benchmark** (Line 5). Depends on the Jev ecosystem and is weaker than the speech track below.

**Top recommendation:** lead with **A2, "Lock first, then shrink"**. It asks how small and how heavily quantised the on-device advisor can be once the spray decision is taken out of its hands, in English, Urdu and Roman Urdu. It reuses the harness, the 150 cases, the Q&A set and gemma-shrink almost as they are, it is Danish's M5 work, and no paper has measured it. Run **A1, "Pixels to sprays"** (risk-controlled severity at deployment precision) as the second paper. **Start the B1 field data collection in January 2027**, because the rust season in Punjab (Feb–Mar) comes once a year. The same fieldwork yields B3's data almost for free.

---

## 1. What we have (from the repo)

| Area | What exists | Key numbers | Where |
|---|---|---|---|
| Segmentation baseline | Anwar et al. 2025 ViT-base + DCFM co-saliency, retrained, ONNX | Paper Table 4 F1 0.638 / IoU 0.471; ours within 1–3 points | `segmentation-baseline/` |
| Light segmenters | PDSNets, PIDNet-S, DeepLabV3+, YOLO26-seg; FP32 and INT8 | Native F1 0.629 / 0.604 / 0.618 / 0.546; INT8 changes F1 by ≤0.006; at the app's 2000 px downscale all lose more than DCFM (PDSNets keeps 81.6%, DCFM 85.5%) | `lightweight-models/eval/downscale_2000_results/SUMMARY.md` |
| Light classifiers | 8 candidates; two transform bugs found and fixed | ViT-Tiny F1 0.756 vs paper ViT-base 0.830 | `lightweight-models/classification/RESULTS.md` |
| **Hue finding** | Grayscale inputs, everything else unchanged | **Every pipeline collapses to F1 ≤ 0.006.** The rust models are close to hue detectors | `lightweight-models/HUE_DEPENDENCE_RESULTS.md` |
| Triage | ViT-Tiny, 29 classes, 12 sources, ONNX | Acc 0.929; field photos 0.906; unseen sources 0.865; ECE 0.06–0.07; retake cutoff 0.54 | `triage-model/exports/.../RESULTS.md` |
| **Severity definition (E2)** | Patch share vs mask/leaf, compared with hand-drawn masks on 90 photos | Old patch share: rank corr 0.84 but same Cobb band only 0.19. Mask/leaf: 0.88. Same spray decision 113/120 test | `paper/EXPERIMENT_PLAN.md`, `paper/cases/severity_def.py` |
| Knowledge base and Q&A | rag_v4: 202 cited rows (171 pass the Pakistan filter); 149 Q&A pairs in 6 categories | | `rag-agent/Dataset/rag_v4/` |
| Retrieval (E1) | BM25, dense, hybrid, RRF | Hybrid R@3 0.712 vs dense 0.627 (+8.4 points, p = 0.016); now in the app | `paper/retrieval/results/RESULTS.md` |
| Case set | 150 cases (photo × farm situation × real Punjab weather), 30 dev / 120 test; Python rules match the Dart rules | | `paper/cases/` |
| Ablation harness (E3) | 10 variants: template … advisor, full (ADRE), audit (Pezego), claim_locked (Provenance Before Prose); EN/UR; seeds; McNemar, Wilcoxon, bootstrap | Waiting on model runs and the agronomist | `paper/harness/` |
| On-device advisor | Gemma 4 E2B via LiteRT-LM; 5 tools; 3×3 tool budget; amount guard; claim-locked spray answers with a template fallback; Urdu by pivoting through English | | `mobile-app/lib/advisor/` |
| gemma-shrink | No-audio repack; script-rule vocabulary trim (exact); corpus "lite" trim | 2,588 → 1,940 MB (vision kept) / 1,711 (text-only) / 1,179 (lite). Same answers on the phone; RAM only −0.1 to −0.3 GB. Same decision in 180/180 harness runs | `gemma-shrink/README.md` |
| Energy | Light vision pipeline on Pixel 9 Pro | 396 J → 56–61 J per photo | Proposal, `mobile-app/POWER_METHODOLOGY.md` |

**Assets that set us apart from published work:**

1. A pixel-masked wheat-rust dataset (NWRD) with a measured severity-to-decision chain, run at the precision the phone actually uses.
2. A rule engine with cited sources, plus a harness that already switches between prompt-level, audit and claim-locked control.
3. A shipped Gemma 4 E2B with a working vocabulary-trim toolchain and on-phone measurements.
4. Urdu throughout the app.
5. Documented negative results: hue dependence, downscale fragility, and Gemma vision answering "no rust" on rusty leaves.

**Gaps that limit us:**

- NWRD is about 100 close-ups from one region and one disease. Crops of one image share a background.
- The farm situations in the cases are generated; only the photos and weather are real.
- There is no agronomist yet.
- There are no real farmer questions and no speech data.

---

## 2. How the review was done

Each pass searched arXiv, Semantic Scholar and Google Scholar (through web search), Dec 2026. Papers dated after June 2026 were found in this search, not recalled. Where we saw only an abstract, the table says so. Read every paper in full before citing it in a submission.

### Pass 1: long list (about 20 ideas) and first prior-work check

| # | Idea | Closest prior work found | Verdict after pass 1 |
|---|---|---|---|
| 1 | Calibration of decision models under compression (Line 1) | [2606.01850](https://arxiv.org/abs/2606.01850), [Zhong et al. ACL 2025](https://aclanthology.org/2025.acl-long.1473), [Singh & Sajjad 2025](https://arxiv.org/abs/2508.16785), [Proskurina 2024](https://arxiv.org/abs/2405.00632) | Crowded; check decision-model-specific work |
| 2 | Agent distillation for small RAG/tool agents (Line 2) | [ACBench](https://arxiv.org/abs/2505.19433), [Kang 2025](https://arxiv.org/abs/2505.17612), [SOD](https://arxiv.org/abs/2605.07725), [DGPO](https://arxiv.org/abs/2508.20324) | **Drop as stated** |
| 3 | Conformal / uncertainty for severity | [Mossina CVPRW 2024](https://arxiv.org/abs/2405.05145), [Luo 2025](https://arxiv.org/abs/2504.07611), [Melki 2025 (weeding)](https://arxiv.org/abs/2501.07185) | Keep; look for the gap |
| 4 | Decision-focused training of segmenters | DFL is all on optimisation layers ([Mandi et al. survey](https://arxiv.org/abs/2307.13565), [DGL](https://arxiv.org/abs/2511.04909)); none on dense prediction | Keep; merge with #3 |
| 5 | Colour shortcut in rust segmentation | [Lin et al. MICCAI 2024](https://arxiv.org/abs/2403.06748) (medical segmentation), [contextual bias in agricultural CNNs](https://arxiv.org/abs/2611.18530) (classification, background) | Keep |
| 6 | Compression hurts Urdu more | [Marchisio et al. 2024](https://arxiv.org/abs/2407.03211), [MT under PTQ](https://arxiv.org/abs/2508.20893), [Calibrating Beyond English](https://arxiv.org/abs/2601.18306) | Known effect; useful as motivation |
| 7 | Explanation consistency after compression (Line 3) | see pass 2 | Check |
| 8 | Runtime benchmarks (Line 4) | many; RESEARCH_LINES already says low novelty | **Drop** |
| 9 | Urdu decision benchmark (Line 5) | [JEVal](https://arxiv.org/abs/2610.03935), multilingual Jev | Weak; fold into the speech track |
| 10 | Vocabulary trimming certificate for safety | [The Vocabulary Tax](https://arxiv.org/abs/2611.19913) | **Fold** into A2 as one compression axis |
| 11 | Translate-then-call tools for Urdu | [Lost in Execution, ACL 2026](https://aclanthology.org/2026.acl-long.2039/), [Arabic prompts with English tools](https://arxiv.org/abs/2601.05101) | **Fold** into A2 as the language axis |
| 12 | VLM → small segmenter distillation (VL2Lite-style) | [VL2Lite, CVPR 2025]; none for disease segmentation (search) | Weak: the vision stage already fits the phone |
| 13 | Foundation-model (SAM/DINO) label-efficient rust segmentation | [DINOv2+SAM priors for wheat disease](https://arxiv.org/abs/2604.05415) | Crowded; useful as a tool only |
| 14 | On-device test-time adaptation | [CTTA-DisDet (detection)](https://www.frontiersin.org/journals/plant-science/articles/10.3389/fpls.2025.1704663/full); an edge-cost critique | Low payoff on NWRD; drop |
| 15 | Field-level severity from few photos (scouting) | [StripeRust-Pocket](https://pmc.ncbi.nlm.nih.gov/articles/PMC11265802) (leaf only), [pest sampling app (Li 2024)](https://eprints.whiterose.ac.uk/id/eprint/218239/) | Keep (B) |
| 16 | Multi-rater severity | Wheat-ear and spike-blast inter-rater studies; no annotator-aware learning for plant severity | Merge into #15 |
| 17 | Spoken Urdu/Punjabi/Saraiki farmer queries | [WER We Stand](https://arxiv.org/abs/2409.11252), [Indian agri ASR benchmark](https://arxiv.org/abs/2602.03868) | Keep (B) |
| 18 | False-premise / sycophancy stress test for farm advice | [AIES 2026 contextual advisory reliability](https://ojs.aaai.org/index.php/AIES/article/download/43268/50828/47374), [DG-EVAL](https://arxiv.org/abs/2603.03294) | Fold into B2 as a test slice |
| 19 | Rust forecasting from repeat images + weather | [Yellow rust in England (weather only)](https://arxiv.org/abs/2501.15677), [UMN NIFA project](https://portal.nifa.usda.gov/web/crisprojectpages/0446297-multi-modal-prediction-and-cross-scale-monitoring-of-wheat-rust-disease-at-the-field-level.html) | Keep (B, risky) |
| 20 | Look-alike yellowing (N deficiency etc.) | [Yellow rust vs N deficiency on Sentinel-2](https://arxiv.org/abs/2306.17207) (satellite) | Keep (B), linked to #5 |

### Pass 2: targeted checks; drop what is done, sharpen the rest

- **Line 1 (decision-model calibration under compression): drop.**
  - [Sirius-Tiamat](https://arxiv.org/abs/2611.26339) compresses a 421M one-pass decision encoder. ECE rises from 5.9% to 39.2% and one label-free temperature restores it. Int8 flips 30% of decisions. It compares rounding with deletion and distillation.
  - The decision-model area has filled quickly: [DecisionRobust](https://arxiv.org/abs/2610.19118), [What Can't Jev Decide?](https://arxiv.org/abs/2610.24929), [LLM-as-Jev](https://arxiv.org/abs/2610.02076), [JEVal with InnerJev](https://arxiv.org/abs/2610.03935).
  - [Calibration-Preserving Pruning](https://arxiv.org/abs/2608.23744) and [the NeurIPS 2026 audit](https://arxiv.org/abs/2610.28937) cover the general compression-and-calibration question.
  - What remains open is **calibration at deployment precision for a perception-to-decision pipeline**. That moves into A1.
- **Line 3 (explanation consistency): drop.** Four 2026 papers cover it (see Summary).
- **Conformal severity: sharpen.**
  - [Lambert et al., MICCAI 2024](https://arxiv.org/abs/2407.19938) already give conformal intervals on *volumes* from segmentation, with weighted CP for shift.
  - [Action-Consistent Conformal Triage](https://www.researchsquare.com/article/rs-11847600/v1) (preprint, abstract only) maps *classifier* outputs to farm actions with conformal sets.
  - The open part is **a decision made on a ratio of two predicted masks** (lesion over leaf), **with asymmetric decision risk**, **under precision and resolution shift** (INT8, the 2000 px downscale) on a phone.
- **Shortcut track: sharpen.** No study of colour shortcuts in plant *lesion segmentation* turned up. In rust, colour is a true symptom, unlike the medical shortcut cases. So the question is when colour is causal and when it is spurious.
- **Controls under compression: sharpen.**
  - [Constrained decoding … scale-dependent semantic gap](https://arxiv.org/abs/2609.23742) and [The Constraint Tax](https://arxiv.org/abs/2605.26128) study *format* validity in small models.
  - [LiteLMGuard](https://arxiv.org/abs/2505.05619) and [SAFESHIELD](https://arxiv.org/abs/2610.07276) study guardrails for small or quantised models.
  - None asks whether *moving the decision into a symbolic engine* raises the compression ceiling.

### Pass 3: look for gaps in the survivors; final scoop check

- **Agent components compressed separately:** none found. The nearest is [He et al., ICLR 2026](https://arxiv.org/abs/2512.21720) (compressor/predictor split, cloud plus device). It supports splitting the agent into a router and a verbaliser.
- **Rules decide, the LLM only verbalises, for a low-resource language:** [LLM-RBMT](https://arxiv.org/abs/2405.08997) (Paiute MT) and [resource-aware neuro-symbolic SLMs](https://arxiv.org/abs/2606.27281) are the closest. Neither involves compression or safety.
- **Small quantised models in Urdu:** [AbjadNLP 2026](https://aclanthology.org/2026.abjadnlp-1.55) reports near-random accuracy for quantised small models on Urdu medical QA. A [NeurIPS 2026 NF4 audit](https://neurips.cc/virtual/2026/162662) finds low-resource "safety collapse" is mostly broken generation. This strongly motivates A2's language axis.
- **Decision-focused or threshold-aware segmentation losses:** none found. [Pixel-precise stress indexing](https://arxiv.org/abs/2607.06585) bins severity by leaf area but trains with ordinary losses.
- **Conformal methods for plant disease *severity*:** none found (agricultural conformal work is all classification).
- **Uncertainty-driven sequential sampling for scouting:** none. Only classical plans ([adaptive cluster sampling with a stopping rule](https://www.deepdyve.com/lp/wiley/application-of-adaptive-cluster-sampling-with-a-data-driven-stopping-I2r5in68lJ), Cornell's app) and UAV path RL.
- **Speech:** [PolySpeech-100](https://arxiv.org/abs/2606.01016), [Hearing to Translate](https://arxiv.org/abs/2512.16378) and [a speech LLM for African languages](https://aclanthology.org/2026.africanlp-main.20.pdf) compare native audio with cascades. None covers Urdu, Saraiki or agriculture, and none uses a decision-level metric.
- **Time series of the same leaves:** [DPP for Ginkgo](https://doaj.org/article/51d2112976134c1a8f68b32ac718b8f5) and synthetic sequences only. None for wheat rust with weather.
- **Final extended search (A1, A2):**
  - A1: only general segmentation-CRC papers ([ReCIRC](https://arxiv.org/abs/2609.38112), [Macro-Mondrian CRC](https://arxiv.org/abs/2610.35035), [industrial defects](https://arxiv.org/abs/2504.17721)). None has a derived-ratio decision or quantization.
  - A2: nothing combining a symbolic decision layer, compression and a low-resource language.

**Dropped in pass 3:**
- VLM → segmenter distillation: the vision stage already meets its budget.
- Test-time adaptation: there is no target-domain data to adapt to.
- Foundation-model segmentation: crowded.

---

## 3. Set A: tracks that use only existing data

"Existing data" here means NWRD, the rag_v4 knowledge base, the 149-pair Q&A set, the 150 cases and the public images the triage pipeline already pulls. It does not include new field collection.

### A1. Pixels to sprays: decision-risk-controlled severity at deployment precision

**Research question.** The spray decision comes from a ratio of two predicted masks (rust pixels over leaf pixels), computed by an INT8 model on 2000 px downscaled photos. Can we guarantee, with finite samples, that false sprays and missed sprays stay below a chosen rate? Does a guarantee calibrated at FP32 still hold on the phone?

**Why it matters for us.** E2 showed that a pipeline can rank photos well (0.84) yet sit on the wrong scale for the decision (same Cobb band only 0.19). The rules use hard thresholds at 2, 5 and 10%. Near a threshold, a point estimate is not enough.

**Novelty against the closest work.**

| Work | What it does | What A1 adds |
|---|---|---|
| [Lambert et al., MICCAI 2024](https://arxiv.org/abs/2407.19938) | Conformal *volume* intervals from segmentation; weighted CP for shift | A *ratio of two predicted structures*; risk on a *decision*, not interval coverage; precision shift |
| [Mossina et al., CVPRW 2024](https://arxiv.org/abs/2405.05145); [Luo et al. 2025](https://arxiv.org/abs/2504.07611) | Pixel-level conformal sets / conditional risk | Risk defined on the downstream action |
| [Melki et al. 2025](https://arxiv.org/abs/2501.07185); [ACCT preprint](https://www.researchsquare.com/article/rs-11847600/v1) | Conformal classification → spray / actions | Severity from segmentation with ordinal bands and abstention ("take another photo") |
| [Doula & Mühlhäuser, NeurIPS 2026](https://arxiv.org/abs/2610.28937); [Sirius-Tiamat](https://arxiv.org/abs/2611.26339) | Quantization breaks conformal validity / flips decisions (text models) | The same failure for dense vision on a real phone, with a fix |
| Decision-focused learning ([survey](https://arxiv.org/abs/2307.13565)) | Losses for downstream optimisation | First use on dense prediction with agronomic thresholds |

**Method.**

1. **Estimators.**
   - Models: PIDNet-S, PDSNets, DeepLabV3+ and the DCFM baseline; FP32 and INT8; native and 2000 px.
   - A leaf mask for each NWRD image: SAM-2-assisted, then checked by hand (a few hours of work, not new data collection).
2. **Calibration** (one function each, run on the phone's own outputs):
   - CQR on severity, with quantile heads;
   - conformal risk control ([Angelopoulos et al., ICLR 2024](https://arxiv.org/abs/2208.02814)) on an asymmetric decision loss (false spray ≠ missed spray);
   - Mondrian by severity band;
   - weighted CP for the downscale shift.
3. **Precision-matched calibration.** Calibrate on FP32 vs on the INT8 ONNX graph actually shipped; measure the coverage gap; propose the matched procedure as the fix.
4. **Decision-focused fine-tuning.**
   - A differentiable soft-area severity term plus a band-margin / regret loss that penalises errors near 2, 5 and 10%.
   - Compare with Dice+BCE. Hypothesis: same F1, much better band agreement and narrower decision sets.
5. **Exchangeability.** Calibrate and test at the *image* level (crops of one image never split across sets); report finite-sample bounds.

**Experiments.**
- Empirical false-spray rate vs nominal α (0.05–0.2).
- Abstention rate at a fixed risk.
- Interval width in percentage points.
- Band agreement.
- FP32-calibrated → INT8 deployed (the gap) vs INT8-calibrated.
- Native → 2000 px.
- On-phone overhead (ms, J), with the existing Benchmark tab.
- External check: the 90 case photos, and PlantSeg's wheat images if a stripe-rust subset exists ([PlantSeg](https://arxiv.org/abs/2409.04038), CC BY-NC-ND, evaluation only).

**Baselines.** Plain thresholding; temperature scaling; MC-dropout and deep ensembles; Lambert's multi-head intervals; classification-style action conformal (ACCT-like, on band labels); decision-agnostic pixel CRC.

**Metrics.** False-spray rate, missed-spray rate, abstention, interval width, band accuracy, decision regret, pixel ECE, energy per photo.

**Compute and data.** About 300 GPU-hours (ensembles, seeds, decision-focused training). Data: NWRD plus leaf masks.

**Risks.**
- About 100 images gives wide intervals. Wide sets are themselves a reportable result ("this is how uncertain a one-leaf decision is"), and they motivate B1.
- NWRD masks are pustule-level, not what a rater scores.
- Scoop risk: medium. Segmentation CRC is active, so post a preprint early.

**Timeline.**

| Weeks | Work |
|---|---|
| 1–2 | Leaf masks, harness |
| 3–5 | Calibration methods, precision gap |
| 6–8 | Decision-focused training |
| 9–10 | Phone measurements |
| 11–12 | Writing |

**Venues.**
1. NeurIPS 2027, main track (A*).
2. AAAI-28, main or AI for Social Impact (A*).
3. ICCV 2027 (A*), only if the method is ready by early March.

---

### A2. Lock first, then shrink: how small can an on-device advisor be when the decision is taken out of its hands? (lead)

**Research question.** For a tool-using advisor, does moving the decision into a rule engine (claim-locking) raise the *compression ceiling*? The ceiling is the smallest model, bit-width and vocabulary at which advice stays as safe as a template. Does locking close the extra loss compression causes in Urdu and Roman Urdu? Can the agent be split into parts that are compressed separately: a router that picks tools, and a small verbaliser that writes the locked claims as farmer-facing Urdu?

**Novelty against the closest work.**

| Work | What it covers | What it leaves open |
|---|---|---|
| [ACBench, ICML 2025](https://arxiv.org/abs/2505.19433) | Agent abilities under PTQ and pruning, English, one control design | Control architecture as a variable; safety; low-resource |
| [Provenance Before Prose](https://arxiv.org/abs/2608.25336); Pezego-HITL (arXiv 2607.13934) | Locking / auditing at full size in the cloud | What locking buys *under compression* |
| [Constraint Tax](https://arxiv.org/abs/2605.26128); [semantic gap](https://arxiv.org/abs/2609.23742) | Format validity under constrained decoding, 0.6–4B | Content safety; a decision layer outside the model |
| [Marchisio 2024](https://arxiv.org/abs/2407.03211); [AbjadNLP 2026 Urdu](https://aclanthology.org/2026.abjadnlp-1.55); [NeurIPS 2026 NF4 audit](https://neurips.cc/virtual/2026/162662) | Low-resource languages break first under quantisation | Whether symbolic locking protects them |
| [The Vocabulary Tax](https://arxiv.org/abs/2611.19913) | Exact and corpus trims; measured on bits per character | Effect on task safety (our gemma-shrink gives one data point: 180/180 same decision) |
| [Lost in Execution, ACL 2026](https://aclanthology.org/2026.acl-long.2039/) | Multilingual tool-call failures | Pivot-through-English (what our app does) vs native tool calls, under compression |
| Agent distillation ([SOD](https://arxiv.org/abs/2605.07725), [ToolOPD](https://arxiv.org/abs/2610.25693)) | Distil the whole agent | Distil only the verbaliser, with a claim-preservation reward |

**Method.**

1. **Grid** (all in `paper/harness`, which already has the variants):
   - **Backbones:** Gemma 4 E2B; Gemma 3 1B and 270M; Qwen3 0.6B and 1.7B; an Urdu-tuned model ([Alif](https://arxiv.org/abs/2510.09051) or UrduLM) as a reference.
   - **Compression:** BF16; INT8; INT4 (AWQ / GPTQ / LiteRT int4); 3- and 2-bit; vocabulary trims (script, corpus) from `gemma-shrink`; Minitron-style width and depth pruning with a short KD.
   - **Control:** `advisor` (prompt-level); `audit`; `claim_locked`; `template` (no LLM, the floor); `agentic_rag` (no rule tool, the ceiling of risk).
   - **Language:** English, Urdu script, Roman Urdu. Roman Urdu versions of the 150 case questions are written by the team: a translation of existing data, not new collection.
   - **Tool interface:** pivot-through-English vs native Urdu tool arguments.
2. **Split-agent compression (the method contribution).**
   - Router: tool choice and arguments. A tiny classifier or constrained decoder; in practice the rules make tool choice nearly deterministic.
   - Verbaliser: locked claims → 2–4 sentences.
   - Distil the verbaliser from the teacher with on-policy distillation, using the existing claim checker (`paper/harness/locking.py`) as reward, so that dropping or altering a locked number is penalised.
   - Hypothesis: a 270M verbaliser matches E2B on safety in all three languages at under 300 MB.
3. **Safe compression frontier.** For each control and language, the smallest file size at which the unsafe-advice rate stays within ε of `template`, with bootstrap CIs across 5 seeds.

**Experiments.**
- **Main:** the frontier plot (size on the x-axis, unsafe rate on the y-axis, one curve per control, one panel per language).
- **Ablations:**
  - Does `audit` *get worse* under compression because its critic weakens?
  - Pivot vs native tools.
  - Vocabulary trim vs bit-width at equal size.
- **Phone:** load time, peak RAM, decode tokens/s, energy for the frontier points on the Pixel 9 Pro and the Galaxy A07 (4 GB). The proposal's "≤ 1 GB advisor" target becomes a measured result.

**Baselines.** Uncompressed cloud models already wired into the harness (qwen3:8b, gemma3:12b); ACBench-style "compress and evaluate" with no control; whole-agent distillation (SFT on teacher traces, SOD-style OPD).

**Metrics.**
- Unsafe advice: false spray approvals, spraying after flowering or inside the re-spray interval, unlisted product, wrong dose.
- Decision accuracy against the rules.
- Locked-claim preservation.
- Unsupported amounts (the app's guard).
- Cross-seed reproducibility.
- Urdu adequacy and fluency: native-speaker ratings on a sample, plus an LLM judge checked against them per variant (cf. [arXiv 2611.30742](https://arxiv.org/abs/2611.30742)).
- Q&A answer correctness on the 149 pairs.
- Size, RAM, latency, energy.

**Compute and data.**
- About 0.5M generations (6 backbones × ~8 compression settings × 5 controls × 3 languages × 900 case-seed runs plus Q&A). About 1,500–2,500 GPU-hours with vLLM, plus about 300 for verbaliser distillation.
- Data exists. The agronomist's references, when they come, are a bonus metric, not a dependency.

**Risks.**
- **"Locking obviously helps."** The contribution is the measured frontier and the *language interaction*, and either outcome is reportable. Pre-register the hypotheses (H1b, H3 in the plan).
- **The farm situations are synthetic.** Already listed as a threat in the plan.
- **Roman Urdu has no standard spelling.** Use two writers per item.
- **Scoop risk:** low to medium.

**Timeline.**

| Weeks | Work |
|---|---|
| 1–2 | Model zoo and quantised builds on the cluster |
| 3–6 | Full grid |
| 7–9 | Verbaliser distillation |
| 10–11 | Phone runs |
| 12–13 | Writing |

An arXiv preprint fits before the G3 gate (Apr 2027).

**Venues.**
1. EMNLP 2027 via ARR (A*).
2. NeurIPS 2027 (A*).
3. ACL 2028 / AAAI-28 (A*) as fallback.

ACL 2027's ARR deadline (4 Jan 2027) is too early.

---

### A3. When the symptom is the shortcut: colour reliance in rust segmentation

**Research question.** Our rust pipelines fall to F1 ≈ 0 without hue. In rust, colour is a true symptom, so the right question is when colour is causal (pustule colour) and when it is spurious (yellowing from any cause). Can a segmenter be trained to keep the first and drop the second, without new labels? Does INT8 make colour reliance worse?

**Novelty.**
- [Lin et al., MICCAI 2024](https://arxiv.org/abs/2403.06748) show shortcuts in medical segmentation, where the shortcut is a non-causal artefact.
- [Contextual bias in agricultural CNNs](https://arxiv.org/abs/2611.18530) covers background cues in classification.
- [Geirhos et al., ICLR 2019](https://arxiv.org/abs/1811.12231) covers texture vs shape.
- [Yellow rust vs N deficiency](https://arxiv.org/abs/2306.17207) works on satellite time series.
- No work separates a *causal-but-overused* colour cue in lesion segmentation. Our grayscale collapse is the motivating result.

**Method.**

1. **Audit with counterfactuals.**
   - Grayscale, hue rotation, channel swaps.
   - *Colour transplant*: rust-coloured, texture-free fills; recoloured healthy chlorosis.
   - *Texture transplant*: pustule texture in green.
   - Measure how the mask and severity respond.
2. **Look-alike test, no new data.** Image-level false-rust rate and spurious severity on look-alike classes the triage merge already holds: N deficiency (IARI), healthy, leaf rust, septoria, powdery mildew (WFD2020, gts), all with licences already checked.
3. **Training.**
   - Colour-environment augmentation with GroupDRO / IRM across synthetic colour environments.
   - A luminance-branch consistency loss.
   - Feature distillation from a colour-robust foundation encoder (DINOv3 / SAM-2).
   - Compare with HSV jitter.
4. **Compression.** Hue sensitivity and look-alike false positives at FP32 vs INT8.

**Experiments, baselines and metrics.**
- Rust F1 on NWRD (must stay ≥ 95% of baseline, per the proposal's target).
- Counterfactual F1 drop.
- Look-alike false-rust rate and mean spurious severity.
- A hue-sensitivity index.
- Baselines: the current PIDNet-S and PDSNets, colour jitter, grayscale-only training, a texture-biased model.

**Compute and data.** About 200 GPU-hours. Data: NWRD plus public look-alike images.

**Risks.**
- Look-alike images have no masks, so only image-level checks are possible. B3 fixes this.
- Novelty may read as "agricultural shortcut paper". Aim for a general method claim (causal-colour disentanglement) or accept a CVPPA workshop.
- If look-alikes are rarely confused, the headline weakens. Run step 2 first (one week) as a go/no-go.

**Timeline.** 8–10 weeks.

**Venues.**
1. ICCV 2027 (A*), only if the method is ready by early March.
2. NeurIPS 2027 (A*).
3. AAAI-28 (A*).

A realistic fallback is the CVPPA workshop at ICCV or CVPR.

---

### A4. Measure, then describe: grounding a small on-device VLM in the specialist's mask

**Research question.** Gemma 4 E2B's vision describes "yellow stripes" but answers *no* when asked whether the leaf has stripe rust (gemma-shrink README). Suppose the specialist's mask and severity are given as a *visual* prompt: an overlay, set-of-mark labels or lesion crops. Do the small VLM's statements about where the rust is, how much there is and what pattern it forms become correct? Can NWRD masks check those statements automatically?

**Novelty.**
- [ARCD](https://arxiv.org/abs/2512.17189) uses expert masks to guide medical VLM decoding (large models, no compression).
- [Visual prompts reduce hallucination](https://aclanthology.org/2025.naacl-short.45/) (NAACL 2025) is general-domain.
- [AgriChain](https://aclanthology.org/2026.lrec-1.177/) (LREC 2026, 3B) and [Agri-CPJ](https://arxiv.org/abs/2604.23701) produce agricultural explanations without pixel ground truth.
- Open: an *automatically verifiable* explanation benchmark built from segmentation masks, for an on-device (≤2B, int4) VLM, with mask-conditioned fine-tuning.

**Method.**
1. Turn every NWRD mask into checkable claims: which region, coverage band, number of stripes or blobs, along the veins or not, which leaf.
2. Compare four inputs: image only; image + text findings; image + mask overlay; lesion crops.
3. LoRA-tune Gemma 4 E2B and a sub-1B VLM on captions derived from the masks.
4. Test int4.

**Metrics.** Claim accuracy, hallucinated claims per answer, contradiction with the specialist, and the rate of the VLM overruling the specialist.

**Compute and data.** About 300 GPU-hours. Data: NWRD only.

**Risks.** About 100 close-up images give claims that follow templates and little diversity, so the novelty is medium. This is the weakest track in set A.

**Timeline.** 8 weeks.

**Venues.**
1. ACM MM 2027 (A*, April-type deadline).
2. EMNLP 2027 (A*).
3. NeurIPS 2027 Evaluations & Datasets (A*).

---

## 4. Set B: tracks that need a new dataset

**Season constraint.** In Punjab, stripe rust shows from about late January to March; harvest is April–May. Any field data must be collected **Feb–Mar 2027** or wait until 2028. B1 and B3 can share one collection campaign. B2 does not depend on the season.

### B1. From leaves to fields: few-photo field severity with sequential sampling and rater-aligned Cobb scores

**Research question.** How many phone photos, taken where, does a farmer need for a field-level spray decision with controlled error? How does pixel severity map to what pathologists record (the modified Cobb scale: percent severity plus response type)? This is where E2's open question ("which raters score visible symptoms?") gets answered.

**Novelty.**
- [StripeRust-Pocket](https://pmc.ncbi.nlm.nih.gov/articles/PMC11265802) gives leaf-level severity, validated against 3 experts on 100 leaves.
- [The pest sampling app (Li 2024)](https://eprints.whiterose.ac.uk/id/eprint/218239/) uses a fixed plan for pests.
- Classical sequential plans ([ACS with a stopping rule](https://www.deepdyve.com/lp/wiley/application-of-adaptive-cluster-sampling-with-a-data-driven-stopping-I2r5in68lJ)) do not use image-model uncertainty.
- [WheatSev / EfficientNet-CBAM](https://www.frontiersin.org/journals/plant-science/articles/10.3389/fpls.2025.1540642/full) classifies severity stages per image.
- Open: an *anytime-valid* stopping rule that combines a calibrated per-photo severity model (from A1) with a model of the raters, and a public field-level dataset that pairs phone photos with multi-rater Cobb scores.

**Data needed.**
- **Fields:** 150–300 plots or fields at 2–3 sites: the NARC Islamabad rust nursery, AARI/WRI Faisalabad, and farmer fields in central and southern Punjab.
- **Photos:** 10–20 geotagged photos per plot at prescribed stops (W- or Z-path), on a budget and a flagship phone.
- **Field scores:** modified Cobb (severity % + reaction type) by **≥2 pathologists** per plot.
- **Leaf subset:** 800–1,000 leaves with leaf and lesion pixel masks plus a per-leaf rater estimate.
- **Paperwork:** consent and access letters.

**Method.**
- A hierarchical model: leaf → stop → field.
- An ordinal rater model (Dawid–Skene-style) that links pixel severity to each rater's Cobb score.
- A sequential decision of spray, don't spray or take another photo, using an e-value / SPRT stopping rule.
- A suggested next stop, chosen to reduce the most uncertainty.

**Baselines.** The app's planned 5-stop average; Binns-style sequential incidence sampling; a single photo; a calibrated single photo (A1).

**Metrics.**
- Decision accuracy against the pathologists' field decision.
- Photos used per decision.
- False-spray rate.
- Model–rater agreement (ICC, weighted κ) compared with rater–rater agreement.

**Compute.** Low (under 200 GPU-hours).

**Risks.**
- Season and site access.
- A low-rust year. Mitigation: nursery plots are inoculated or naturally heavily infected.
- Finding two raters.

**Timeline.** Protocol and permissions in Dec–Jan; collection Feb–Mar 2027; annotation in April; models in May–June.

**Venues.**
1. AAAI-28, AI for Social Impact (A*).
2. NeurIPS 2027 Evaluations & Datasets (A*). Tight: the deadline falls about 6 weeks after collection.
3. KDD 2028, Applied Data Science (A*).
4. CVPR 2028 (A*) for a vision-heavy version.

---

### B2. Spoken questions from Urdu, Punjabi and Saraiki farmers: an on-device speech-to-advice benchmark

**Research question.** For farmers who cannot read easily, which gives safer advice from a spoken question:
- a native-audio small model (Gemma 4 E2B's audio encoder, which `gemma-shrink` currently *strips*, 104 MB), or
- an on-device ASR cascade (Whisper-small or MMS, fine-tuned) feeding the advisor?

The comparison is on product, dose and decision correctness, not word error rate, across Urdu, Punjabi and Saraiki recorded in real conditions.

**Novelty.**
- [WER We Stand](https://arxiv.org/abs/2409.11252) (Urdu ASR, 1.3 h of conversation) and [Whisper n-shot on Urdu and Punjabi](https://aclanthology.org/2025.chipsal-1.20) are not agricultural and report WER only.
- [The Indian agricultural ASR benchmark](https://arxiv.org/abs/2602.03868) covers Hindi, Telugu and Odia.
- [PolySpeech-100](https://arxiv.org/abs/2606.01016) and [Hearing to Translate](https://arxiv.org/abs/2512.16378) compare end-to-end models with cascades, but not on a downstream decision or on a phone.
- No Saraiki resource was found. Pakistan's farmer helpline data is not public.
- The AIES 2026 reliability framing ([link](https://ojs.aaai.org/index.php/AIES/article/download/43268/50828/47374)) suggests adding a *false-premise* slice, for example "my neighbour says spray double".

**Data needed.**
- 3,000–6,000 spoken questions (about 30–50 h) from 150–300 farmers, collected with consent through extension workers and WhatsApp voice notes.
- Transcripts in Urdu script and Roman Urdu; tags for product, dose, variety and date.
- Each question tied to a field state (scan or diary), so that the correct advice is defined by our rules.
- About 500 questions answered by an agronomist.
- Noise conditions: field, motorbike, crowd.
- Ethics approval.

**Method.**
- Cascades: Whisper, MMS, Seamless, with and without fine-tuning, feeding the A2 advisor.
- Native audio: Gemma 4 E2B with and without LoRA on the audio adapter.
- Entity-aware decoding: biasing toward the product and variety lexicon.
- All at int4.

**Metrics.** WER/CER; entity error rate (products, doses, varieties: the safety-critical ones); intent accuracy; downstream decision accuracy and unsafe-advice rate; latency and energy on the Galaxy A07.

**Compute.** About 500–1,000 GPU-hours.

**Risks.**
- Collection effort and consent.
- Transcription conventions for Saraiki.
- Gemma's audio may be weak in Urdu; that would itself be a result.

**Timeline.** Collection Jan–Apr 2027 (not seasonal); models in May–July.

**Venues.**
1. EMNLP 2027 (A*).
2. NeurIPS 2027 Evaluations & Datasets (A*).
3. Interspeech 2028 (CORE A).

---

### B3. Yellow is not rust: a look-alike benchmark with pixel masks for yellowing wheat

**Research question.** How often do phone models and VLMs call abiotic yellowing "stripe rust"? Abiotic causes here are N deficiency, drought, herbicide injury, senescence and BYDV; the other diseases are leaf rust, septoria and powdery mildew. Does training on look-alikes with symptom masks fix the colour shortcut from A3?

**Novelty.**
- Existing wheat sets (WFD2020, Wheat Plant Diseases, IARI) have class labels but no abiotic look-alikes with masks.
- [PlantSeg](https://arxiv.org/abs/2409.04038) has no abiotic classes.
- [Yellow rust vs N deficiency](https://arxiv.org/abs/2306.17207) works at satellite scale.

**Data needed.**
- 3,000–5,000 field photos of yellowing leaves, with the cause confirmed by a pathologist. Use agronomy plots with known treatments: N-rate trials, herbicide trials, drought plots.
- Symptom pixel masks for about 1,000.
- Collected in the same Feb–Mar campaign as B1.

**Method.** Extends A3's training method to real look-alikes; adds an "abstain: not rust" option to A1.

**Metrics.** Look-alike false-rust rate; per-cause confusion; mask IoU on symptoms; Cobb band errors caused by look-alikes.

**Compute.** About 200 GPU-hours.

**Risks.** Confirming the cause takes lab tests for some classes (BYDV); restrict to plots where the treatment is known.

**Venues.**
1. NeurIPS 2027 Evaluations & Datasets (A*).
2. CVPR 2028 (A*).
3. AAAI-28 (A*).

---

### B4. Will it cross the line? Short-horizon severity forecasts from repeat photos and weather

**Research question.** Given 2–3 photos of the same tagged leaves taken days apart, plus local weather, can we forecast with a calibrated probability whether severity will cross the spray threshold within 7–10 days, earlier than a single photo or a weather-only model can? That would change "spray now / monitor" into a timing decision.

**Novelty.**
- [Yellow rust in England](https://arxiv.org/abs/2501.15677) forecasts from weather and records, with no images.
- [The UMN project](https://portal.nifa.usda.gov/web/crisprojectpages/0446297-multi-modal-prediction-and-cross-scale-monitoring-of-wheat-rust-disease-at-the-field-level.html) uses UAV and satellite data.
- [The SEIR rust model (El Jarroudi 2025)](https://orbi.uliege.be/bitstream/2268/335492/1/El%20Jarroudi%20et%20al.%202025.pdf) is mechanistic.
- [DPP for Ginkgo](https://doaj.org/article/51d2112976134c1a8f68b32ac718b8f5) uses image sequences of another crop.
- Open: phone-image time series of tagged wheat leaves combined with a latent-period prior. The app already runs an infection-event weather model.

**Data needed.**
- 200–400 tagged leaves in 20–40 plots (inoculated nursery and farmer fields), photographed every 2–3 days for 6–8 weeks.
- A weather logger on site.
- Masks for a subset.
- Pathologist scores weekly.

**Method.** A hybrid model: mechanistic latent-period and infection-weather state plus a learned correction from image features; conformal prediction intervals on time-to-threshold.

**Metrics.** Brier score and AUROC for crossing within 7 days; lead time gained; regret of spray timing.

**Risks.**
- **The highest of all tracks:** one season, labour-intensive, weather-dependent.
- Treat it as an add-on to the B1 campaign (the same plots), not a standalone bet.

**Venues.**
1. AAAI-28 (A*).
2. KDD 2028 (A*).
3. NeurIPS 2027 (A*) if the season gives clean data.

---

## 5. Venue deadlines (checked 8 Dec 2026)

"Official" means read on the venue's own site. "Projected" or "tentative" means a third-party tracker or last year's pattern; check again before planning around it.

| Venue | CORE | Next deadline | Status | Source |
|---|---|---|---|---|
| CVPR 2027 | A* | 16 Nov 2026 | **Passed** (official); CVPR 2028 ≈ Nov 2027 | [cvpr.thecvf.com](https://cvpr.thecvf.com/Conferences/2027/Dates) |
| MobiSys 2027 | A (CORE2023; A* request declined) | 4 Dec 2026 | **Passed** (official) | [sigmobile.org/mobisys/2027](https://www.sigmobile.org/mobisys/2027/) |
| MobiCom 2027 | A* | Summer cycle 2 Sep 2026 passed; winter cycle TBD | Official page | [sigmobile.org/mobicom/2027](https://sigmobile.org/mobicom/2027/cfp.html) |
| ACL 2027 (Kyoto, 17–22 Aug) | A* | ARR 4 Jan 2027 | Official | [2027.aclweb.org](https://2027.aclweb.org/) |
| IJCAI 2027 | A* | ≈ 4–15 Jan 2027 | Projected (no official call found) | [OpenCurious](https://www.opencurious.com/ai-conference-deadlines/ijcai-2027) |
| ICML 2027 | A* | Abstract 14 Jan, paper 22 Jan 2027 | Official | [icml.cc](https://icml.cc/Conferences/2027/Dates) |
| Interspeech 2027 (São Paulo) | A | ≈ 9 Feb 2027 | Unconfirmed | [OpenCurious](https://www.opencurious.com/ai-conference-deadlines/interspeech-2027) |
| KDD 2027 (cycle 2) | A* | Feb 2027 | Unconfirmed | [OpenCurious](https://www.opencurious.com/ai-conference-deadlines/kdd-2027) |
| ICCV 2027 | A* | ≈ 6–8 Mar 2027 | Projected (no official call) | [OpenCurious](https://www.opencurious.com/ai-conference-deadlines/iccv-2027) |
| ACM MM 2027 (Hong Kong) | A* | ≈ April 2027 | Dates TBA; 2026 was 1 Apr | [acmmm.org](https://acmmm.org/) |
| NeurIPS 2027 (main + Evaluations & Datasets) | A* | ≈ early May 2027 | Not announced; 2026 was 4 May (abstract) / 6 May (paper) | [NeurIPS 2026 E&D call](https://neurips.cc/Conferences/2026/CallForEvaluationsDatasets) |
| EMNLP 2027 | A* | ARR ≈ 28 May 2027 | Tentative | [Bibby May 2027](https://trybibby.com/conference-deadlines/may-2027) |
| AAAI-28 (main, AI for Social Impact) | A* | ≈ late Jul 2027 | Not announced; AAAI-27 was 21/28 Jul 2026 | [AAAI-27 AISI call](https://aaai.org/conference/aaai/aaai-27/aisi-call/) |
| ICLR 2028 | A* | ≈ late Sep / early Oct 2027 | Projected | — |

Ranks are CORE2023. MobiSys and ACM MM were checked on the [CORE portal](https://portal.core.edu.au/conf-ranks/). Interspeech is A according to ISCA's own page. The rest are well established; recheck before any formal document.

---

## 6. Ranked shortlist and recommendation

| Rank | Track | Set | Novelty | Feasibility by May 2027 | Fit with our work | First venue |
|---|---|---|---|---|---|---|
| **1** | **A2 Lock first, then shrink** | A | High (no prior on control × compression × low-resource) | High: harness, cases, gemma-shrink done | Danish M5 + Zain M4; answers the proposal's ≤1 GB target | EMNLP 2027 / NeurIPS 2027 |
| **2** | **A1 Pixels to sprays** | A | Medium-high (decision on a mask ratio, precision shift, decision-focused loss) | High, but the data are small | Rafay M1/M2; builds on E2 | NeurIPS 2027 / AAAI-28 |
| **3** | **B1 Leaves to fields** | B | High; new public dataset | Medium (season, raters) | Answers E2's rater question; gives A1 external validation | AAAI-28 AISI / NeurIPS 2027 E&D |
| 4 | B2 Spoken farmer questions | B | High for Urdu/Saraiki agriculture | Medium (collection, consent) | Zain (Urdu); reuses the A2 advisor | EMNLP 2027 / NeurIPS E&D |
| 5 | A3 Colour shortcut | A | Medium | High (8–10 weeks) | Builds on the hue finding | ICCV 2027 / workshop |
| 6 | B3 Look-alike benchmark | B | Medium-high | Medium; same campaign as B1 | Completes A3 | NeurIPS E&D / CVPR 2028 |
| 7 | A4 Mask-grounded small VLM | A | Medium | High | Uses the Gemma vision we ship | ACM MM 2027 |
| 8 | B4 Threshold forecasting | B | High | Low (one season) | Add-on to B1 plots | AAAI-28 |

**Top recommendation: A2.**

1. **It is the gap we are best placed to fill.** Nobody has measured how the control architecture changes what compression costs, and nobody has done it for a low-resource language on a phone. We already own every piece: the variants, the 150 cases with a deterministic reference, the claim checker, an exact vocabulary trim, and the on-phone benchmark.
2. **It turns the FYP's research core into the paper.** The proposal's M5 ("compact advisor ≤ 1 GB + faithfulness study") becomes a frontier plot with a measured answer instead of a single model file.
3. **Either outcome is publishable.** If locking lets a 270M verbaliser match E2B in Urdu, that is a deployable result. If it does not, the frontier shows exactly where low-resource generation breaks.
4. **The data dependency is soft.** The headline metrics need no expert. The agronomist's references strengthen the paper but do not block it.

**Suggested plan for the three of us:**

- **Danish and Zain:** A2 now. The cluster runs the grid in Jan–Feb; distillation in March; preprint before G3 (Apr 2027); submit to NeurIPS 2027 (early May) or EMNLP 2027 (late May).
- **Rafay:** A1 in parallel (Jan–Apr), feeding the app's "take another photo" abstention.
- **Everyone, two days this month:** write the B1 and B3 field protocol and request access to the NARC and AARI nurseries, so photos are taken in Feb–Mar 2027. Without that, set B slips a full year.
- **A3** is a quick week-1 go/no-go check (the look-alike false-rust rate). Continue only if look-alikes are actually confused.

**Changes to existing docs this implies** (not made here):
- `docs/RESEARCH_LINES.md`: Line 1 is covered by Sirius-Tiamat, arXiv 2606.01850 and the NeurIPS 2026 audit. Lines 2 and 3 are crowded. Point Danish to A2.
- `paper/LITERATURE.md`: add ACBench, the Constraint Tax, Lambert MICCAI 2024 and the low-resource quantisation papers.
