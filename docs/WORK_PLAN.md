# AgriVision Agent: MVP Work Plan

Last updated 22 Nov 2026. Research lines for Danish: [RESEARCH_LINES.md](RESEARCH_LINES.md).

## Goal and MVP

The MVP is the **farmer build** of the app. A farmer takes a photo, the app says which crop and problem it sees, and for wheat rust it measures severity and gives spray advice from a fixed rule table, all offline. Distillation research runs alongside and feeds smaller models into the same app later.

The MVP is done when:

- A farmer can scan a leaf, see the crop + problem + confidence, and get advice in Urdu or English.
- Wheat stripe rust photos go through the existing rust pipeline (mask, % affected, Cobb score) and get a rule-based recommendation (spray / monitor / no spray, product, dose, pre-harvest interval).
- Other crops and diseases from the triage model get a label and a short advice card.
- Every scan is saved to history with date and location.
- The farmer APK installs on a mid-range Android phone and works with no internet after the one-time Gemma download.

| Member | Track | Owns |
| --- | --- | --- |
| Rafay | App MVP | `mobile-app/` farmer build: flow, storage, rules, Urdu, integration |
| Zain | Triage model | `triage-model/`: crop/disease classifier that routes photos to the rust pipeline |
| Danish | Research | LLM/VLM distillation and compression for on-device use |

## How the pieces fit

Zain's model sits in front of the existing rust pipeline and decides where each photo goes; Danish's work replaces the Gemma model at the end; Rafay builds everything the farmer touches.

![Scan flow: who owns each step](img/scan_flow.png)

The only hand-offs are files: Zain delivers `triage.onnx` + `labels.json`, Danish delivers a model file. Agree the formats in week 1 and nobody waits on anyone.

## Rafay: app MVP

All work is in `mobile-app/`, farmer flavour (`flutter run --flavor farmer -t lib/main_farmer.dart`). The research flavour stays as the test bench for Danish's benchmarks.

- [x] **Triage integration.** `TriageClassifier` in Dart against Zain's contract (next section), tested with the dummy model in `triage-model/exports/dummy/` until his model lands. Router: wheat rust → rust pipeline; anything else → label + advice card; low confidence → "retake photo".
- [x] **Scan flow.** Home → take/pick photo → result screen (crop, problem, confidence, mask overlay for rust, % affected, Cobb score) → advice → save.
- [x] **Rule-based rust advice.** `assets/rules/rust_rules.json`: severity × crop stage × variety × weather → no spray / monitor / spray, with product and dose; every rule cites `rag_v4` rows and is unit tested. Gemma explains the decision; it never picks the chemical. **Waiting on Miss Momina's review:** the Pakistani doses come from one commercial source, no Pakistani pre-harvest interval is verified (the app says "read the label"), and the resistant-variety threshold (10%) is our own judgement. Once she signs off, fill in `reviewed_by` and the app drops its "not yet checked" warning.
- [x] **History.** SQLite: scans (photo path, date, GPS, result, advice). List screen, tap to reopen.
- [x] **Farmer logs.** Diary tab with "I sprayed / irrigated / fertilised" buttons (date changeable, spray asks which product), plus "I sprayed" on a spray result; the rules read the last spray date and its FRAC group.
- [x] **Urdu.** English + Urdu for every farmer screen (`mobile-app/lib/l10n/app_ur.arb`), the spray rules (`ur` fields in `rust_rules.json`) and class names; right-to-left layout; farmer build opens in Urdu with an English switch. **Zain:** please check the wording in `app_ur.arb` and `rust_rules.json`. The farmer Advisor answers in Urdu too.
- [ ] **Release.** Signed farmer APK, tested on one mid-range phone offline. App icon done. Build with `flutter build apk --release --flavor farmer -t lib/main_farmer.dart --split-per-abi` and ship the `arm64-v8a` APK (199 MB; one APK for all CPU types is 234 MB). Still to try on a real phone: dropping the Qualcomm NPU libraries (`libQnnHtp*Skel.so`, ~45 MB) that LiteRT-LM bundles, if the Advisor still loads without them. Release signing still uses the debug key.
- [x] **UX redesign.** Every farmer screen rebuilt in the "Fasal" design (Material 3 Expressive, Noto Naskh Arabic + Google Sans Flex; Gulzar until 17 Dec 2026) after the [UX audit](UX_AUDIT.md); progress table at the end of the audit.
- [ ] **Stretch: field scouting.** 5 photos across a field → one field summary.

**Fallback, with Danish: Gemma 4 vision.** If the research doesn't produce a smaller model in time, the app uses the Gemma 4 model it already ships as a vision-language model: pass the photo plus the rust pipeline's results and ask it to explain. Set this up early so the final app never depends on research results.

Done means: a non-technical person can install the APK, scan three photos (rust, another disease, a random object) and get a sensible answer for each without help.

## Zain: triage model

Zain builds one small image classifier that tells the app **which crop and which problem** a photo shows, so wheat rust goes to the rust pipeline and everything else still gets an answer. The pipeline is ready in [`triage-model/`](../triage-model/README.md); its README has a step-by-step quick start.

**Classes (first version, 33 in `triage-model/classes.yaml`):**

- Wheat: healthy, yellow (stripe) rust, brown (leaf) rust, black (stem) rust, aphid, mite, stem fly, powdery mildew, septoria, nitrogen deficiency, smut/bunt
- Cotton, rice, maize, sugarcane: healthy + the main diseases each dataset has
- `not_a_leaf`: random non-plant photos, so junk photos are rejected

**Tasks:**

- [ ] Run `python -m triage.download`, get the manual datasets it lists, and check each licence.
- [ ] Run `python -m triage.build_dataset` and fix any UNMAPPED folders in `sources.yaml`.
- [ ] Add a few hundred phone photos of non-leaf things to `data/raw/negatives/phone/` (no grass or weed close-ups).
- [ ] Check the Urdu class names in `classes.yaml`.
- [ ] Train MobileNetV3-Large, EfficientNet-Lite0 and ViT-Tiny (the app already runs ViT-Tiny). 224×224 input.
- [ ] Evaluate: the script picks the "retake photo" cutoff on validation and reports field-photo and unseen-dataset scores.
- [ ] Export to INT8 ONNX, check the INT8 model changes < 2% of answers.
- [ ] Report: accuracy and macro-F1 overall and **on field photos only**, confusion matrix, size in MB, latency on the phone (Benchmark tab).

**Deliverable contract** (what Rafay codes against):

| File | Contents |
| --- | --- |
| `triage.onnx` | INT8, input `pixel_values` `[N,3,224,224]` float RGB, output `logits` `[N,C]` |
| `triage_preprocess.json` | resize method, mean, std, retake threshold |
| `labels.json` | index → `{id, crop, condition, en, ur, route}`; `route` = `rust_pipeline`, `advice_card` or `reject` |
| `advice.json` | one or two lines of advice per non-rust class, English and Urdu |
| `RESULTS.md` | metrics above + the cutoff |

**Watch out:** PlantVillage photos are lab shots on plain backgrounds; models trained on them score 99% and fail on phone photos. Report field-photo accuracy separately. That is the number the panel will ask about.

Done means: on held-out field photos the model routes wheat rust correctly at least 90% of the time and rejects most non-leaf photos, at under 10 MB.

## Danish: distillation research

Danish's question: **how small can the on-device language model get before its wheat-rust advice and tool calls get worse?** Today the app runs Gemma 4 E2B (2.59 GB) through LiteRT-LM. Work goes in a new `llm-compression/` folder. Publishable research lines are in [RESEARCH_LINES.md](RESEARCH_LINES.md).

**Tasks:**

- [ ] **Baseline.** Score Gemma 4 E2B on the existing evaluation set (`rag-agent/` RAGAS set, 200-fact `rag_v4` knowledge base): answer correctness, faithfulness to retrieved facts, tool-call accuracy, Urdu quality. Measure RAM, time to first token and tokens/s on the phone with the research build's Benchmark tab.
- [ ] **Training data.** Use the teacher (Gemma 4 E2B or a larger model on a GPU) to generate a few thousand question → retrieved facts → tool calls → answer traces from the knowledge base, in English and Urdu.
- [ ] **Distillation** into a smaller student (e.g. Gemma 3 1B / 270M or Qwen3 0.6B). Compare plain fine-tuning on teacher outputs, logit (KL) distillation, on-policy distillation.
- [ ] **Pruning.** Minitron-style width/depth pruning of the teacher, then a short distillation to recover.
- [ ] **Quantisation.** INT8 vs INT4 for the best student.
- [ ] **Runtime.** Same model on LiteRT-LM vs llama.cpp: speed, RAM, battery.
- [ ] **Explanation check.** Does the compressed model still give the same reason for the same advice as the full one?

**Decision-model paper:** lead the paper on whether decision models stay calibrated when compressed (see the research direction section below and RESEARCH_LINES.md). It reuses the compression pipeline above.

**Fallback, with Rafay:** set up Gemma 4 E2B's image input in the app (photo + rust pipeline results → explanation), so the MVP ships with a working vision-language model even if no compressed model is ready.

**Deliverable:** a model file the app can load (`.litertlm` for flutter_gemma, or GGUF if llama.cpp wins), plus `llm-compression/RESULTS.md` with a size → quality → speed table. Rafay swaps it in behind the same `GemmaService` interface.

Done means: a model under 1 GB that keeps at least 90% of the baseline's answer correctness and tool-call accuracy and runs at least 2× faster on the test phone.

## Datasets

No single public dataset covers all our wheat classes, so the triage model is a merge. Every dataset below is already listed in `triage-model/sources.yaml`; `python -m triage.download` fetches the automatic ones and tells you where to get the rest. Licences are as the dataset page states them; check again before publishing results.

**Main sources**

| Dataset | Crop | Classes | Size | Where taken | Licence | How to get |
| --- | --- | --- | --- | --- | --- | --- |
| [WFD2020, Wheat Fungi Diseases](https://wfd.sysbio.ru/) (Plants 2021) | Wheat | yellow rust 457, leaf rust 655, stem rust 591, septoria 185, powdery mildew 277, healthy 299 | 2,414 | field, expert-labelled | Non-commercial research only, must cite | Request form on the site (4.8 GB) |
| [Wheat Plant Diseases Dataset](https://zenodo.org/records/15056571) (2025) | Wheat | aphid, mite, stem fly, stem/leaf/stripe rust | 14,155 | not stated | CC BY 4.0 | gts.ai (Zenodo only has a PDF) |
| [Wheat N deficiency + leaf rust](https://data.mendeley.com/datasets/th422bg4yd/1) (IARI, 2020) | Wheat | leaf rust, N deficiency, healthy | 1,159 | India, field | CC BY 4.0 | Mendeley |
| [Wheat Leaf Dataset](https://data.mendeley.com/datasets/wgd66f8n6h/1) (2021) | Wheat | stripe rust, septoria, healthy | 407 | Ethiopia, field | CC BY 4.0 | Mendeley (held out as unseen test) |
| [CGIAR Computer Vision for Crop Disease](https://www.kaggle.com/datasets/shadabhussain/cgiar-computer-vision-for-crop-disease) | Wheat | leaf rust, stem rust, healthy | not checked | field | check on Kaggle | Kaggle |
| [Cotton Crop Diseases, Southern Punjab](https://zenodo.org/records/17011709) | Cotton | diseased/healthy leaf and plant, bollworm, fusarium, mealybug, red ant, thrips | 250 MB | Pakistan, field | CC BY 4.0 | automatic |
| [CoSEV](https://data.mendeley.com/datasets/y7544ghy3y) (2023) | Cotton | leaf curl severity | 496 | smartphone, field + controlled | CC BY 4.0 | Mendeley |
| [Cotton leaves, Shaheed Benazirabad](https://data.mendeley.com/datasets/nmjxz73z6y/1) (2022) | Cotton | not stated on page | not stated | field | CC BY 4.0 | Mendeley (held out as unseen test) |
| [Sugarcane Disease Dataset](https://data.mendeley.com/datasets/7fbnxcbnhp/1) (Dec 2024) | Sugarcane | 5 diseases, dried, healthy | 3,358 | field | CC BY 4.0 | Mendeley |
| [15 Crop and 45 Disease](https://data.mendeley.com/datasets/8fr7grr73p/1) (Mar 2026) | 15 crops incl. rice, maize | 45 disease + healthy | not stated | mixed field + public sets | CC BY 4.0 | Mendeley |
| [20k+ Multi-Class Crop Disease Images](https://www.kaggle.com/datasets/jawadali1045/20k-multi-class-crop-disease-images) | Wheat, maize, cotton, sugarcane, rice | not checked | 20k+ | not stated | check on Kaggle | Kaggle |
| [PlantWild v1](https://huggingface.co/datasets/uqtwei2/PlantWild) (ACM MM 2024) | many | 89 classes, in-the-wild web images | 18,542 | web | CC BY-NC-ND 4.0 (research only) | automatic |
| [PlantDoc](https://github.com/pratikkayal/PlantDoc-Dataset) | 13 species | 17 diseases | 2,598 | web images, not lab | CC BY 4.0 | automatic (held out as unseen test) |
| COCO 2017 val sample | none | `not_a_leaf` | 2,000 | everyday scenes | annotations CC BY 4.0, images Flickr licences | automatic |
| NWRD (ours, `data/nwrd`) | Wheat | stripe rust | 91 unique | field | ours | in the repo |

**On request or not yet public**

| Dataset | Crop / classes | How to get it |
| --- | --- | --- |
| [Rust and Smut Detector](https://zenodo.org/records/14770332) (NED University, 2025) | Wheat: healthy, common bunt, loose smut, stem rust, brown rust | Restricted on Zenodo: request access |
| [Wheat_Rust_HLSS](https://ieee-dataport.org/documents/wheatrusthlss) | Wheat: healthy, stem/leaf/stripe rust | IEEE DataPort subscription |
| [WL-Disease](https://www.frontiersin.org/journals/plant-science/articles/10.3389/fpls.2025.1676798/full) (Nov 2025) | Wheat: brown/yellow rust, blight, mildew, septoria, healthy; 6,513 | Email the corresponding author |
| [WheatDisease-HRY](https://cspub-ijcisim.org/index.php/ijcisim/article/view/3694) (Jul 2026) | Wheat: yellow rust, brown rust, healthy; 2,672 | "Not yet available"; email authors |
| [WheatSev](https://www.frontiersin.org/journals/plant-science/articles/10.3389/fpls.2025.1540642/full) (2025) | Wheat rust severity; 5,438 | Email authors. Useful for severity later |

**Checked and not used:** [PlantSeg](https://arxiv.org/abs/2409.04038) and [CDDM](https://huggingface.co/datasets/Nadhari/Crop-Disease-Domain-Multimodal) (both CC BY-NC-ND; CDDM's mirror may not hold the images); [LeafNet](https://arxiv.org/abs/2602.13662) (no wheat or cotton); small Roboflow wheat-rust sets with no stated origin.

**Related work for Zain's report:** [CropCop](https://arxiv.org/abs/2608.25539) (Aug 2026) built a 120-class plant-health model as a 22.6 MB INT8 mobile file at 98.5% accuracy, but on its own internal test only; its authors say it was not tested on unseen farms or real phones. A [lightweight CNN benchmark](https://arxiv.org/abs/2508.10817) (101 classes, PlantDoc + PlantVillage + PlantWild) reached 94.7% with EfficientNet-B1. Our unseen-source and field-photo scores are exactly the gap both leave open. Background on why lab-trained models fail in the field: [data-centric review of plant disease datasets](https://arxiv.org/abs/2610.07087) (Oct 2026).

## Jev and decision models: worth it?

**Verdict: yes as a research direction, no as part of the MVP app.** Jev itself can't ship in our app: it runs only in the cloud, Urdu support isn't stated, and its image input isn't production-ready. But the idea behind it fits us well: a small model that answers fixed questions with trustworthy probabilities instead of writing text.

**What Jev is.** [Jev](https://typesafe.ai/blog/introducing-system-one-models-and-jev) is TypeSafe AI's "System One" decision model, released 15 Sep 2026. You give it a state (text or JSON) and typed questions. It writes no prose; it returns a choice from up to 255 options with a probability for each, a score on 2–10 levels, a yes/no probability, or a bounding box. All questions run in parallel in 70–500 ms (TypeSafe's figure; about 0.5 s measured independently). It is trained with "RL for Calibrated Decisions", so a 0.9 means roughly 90%. It costs $0.042 per million input tokens; the model size is not published ([Braintrust guide](https://www.braintrust.dev/articles/what-is-jev), [TypeSafe docs](https://docs.typesafe.ai/introduction)).

**How good it is.** On the [JEVal benchmark](https://arxiv.org/abs/2610.03935) (10,938 decision questions), Jev scores 78.4% and is better calibrated than every chat LLM tested; the best LLMs reach 80–81% with 2–3× worse calibration. It trails LLMs by 3–6 points in specialist domains, is weak at counting, dates and arithmetic, and leans toward the first option listed. Agents steered by Jev did worse on long tasks (66% vs 78% on tau-bench). No agricultural use is published.

**Counterparts** (open models doing the same job, from JEVal's Table 1 plus model cards):

| Model | Sizes | JEVal accuracy / calibration error | Built from, how | Licence | Images? Languages | Phone-sized? |
| --- | --- | --- | --- | --- | --- | --- |
| [Jev](https://typesafe.ai/blog/introducing-system-one-models-and-jev) (TypeSafe) | not published | 78.4% / 0.053 | RL for calibrated decisions | Closed API; [terms](https://typesafe.ai/legal/mca) forbid distilling its output | images in beta; languages not stated | No, cloud only |
| [SII-Decision](https://sii-research.github.io/sii-decision/) | 4B, 27B | 27B: 79.2% / 0.015; 4B: 71.9% / 0.084 | Qwen3.5 / Qwen3.8; self-distils its own reasoning into a direct answer | Apache-2.0 | text | 4B borderline |
| [Kev](https://github.com/jaredpalmer/kev) | 0.8B, 4B, 9B, 27B | 27B: 77.2% / 0.036; 0.8B: 49.6% / 0.043 | Qwen3.5 + small LoRA and a pointer head, temperature-calibrated | Apache-2.0 | text; English only | 0.8B yes |
| [Intern-Decision](https://github.com/InternLM/Intern-Decision) | 0.8B, 2B, 4B | 4B: 70.7% / 0.015; 2B: 55.7% / 0.021 | Qwen3.5, vision tower kept, temperature-calibrated | Apache-2.0 code, Qwen terms on weights | text + images | 0.8B / 2B yes |
| [Nimble-9B](https://github.com/bespokelabsai/nimble) | 9B | 73.9% / 0.105 | Qwen3.5 LoRA on 2,676 synthetic examples | Apache-2.0 | text; English | No |
| [OpenJev](https://huggingface.co/AlexWortega/openjev) | 0.8B–35B | 4B: 70.2% / 0.147 | Qwen3.5 as an entailment classifier | MIT | v2 takes images; English | 0.8B yes |
| [AnyJev](https://github.com/nokia-applied-research/AnyJev) (Nokia) + Tacit | method; Tacit 1.7B–9B | not in JEVal | Training-free: reads a typed decision from any LLM in one pass | Apache-2.0 | llama.cpp backend planned | Method runs on any LLM, incl. our Gemma |

**Where it would fit in AgriVision:**

| Decision in the app | Today | With a decision model | Worth it? |
| --- | --- | --- | --- |
| Route the photo (rust / other / retake) | Zain's triage model | Jev's image mode isn't production-ready | No: keep the image model |
| Spray / monitor / no spray | Rule table | Code computes severity, weather risk, days since last spray; a decision model handles only fuzzy inputs | Rules stay primary ("[code owns the simulation, Jev owns the evaluation](https://arxiv.org/abs/2610.01834)") |
| Understanding what the farmer types or says in Urdu | Gemma | Classifies intent and fills logs with a probability; low confidence → ask again | Yes, good fit |
| Safety check on Gemma's answer (grounded? names a product not in the table?) | None | Yes/no questions with probabilities; block or regenerate | Yes, strongest fit |
| Scoring Danish's compressed models | RAGAS + manual | Jev's API as a cheap judge, at development time only | Yes, usable now |

**Recommendation:** no Jev dependency in the MVP (the app is offline). Danish can use Jev's API now as a cheap judge for the evaluation set (development machines only, never farmer data). Any on-device decision model must be built from Gemma's own answers or open decision models, never from Jev's outputs: TypeSafe's customer agreement forbids training models on them. Keep counting, Cobb scoring and date logic in code.

## Research direction: a publishable paper on decision models

The full version, with five candidate lines, is in [RESEARCH_LINES.md](RESEARCH_LINES.md). In short: "decision models inside a farm app" is an application study (applied journal or workshop). The publishable question is about decision models themselves: **do they stay calibrated when compressed?** Their whole selling point is calibration, measured only at full precision on servers; quantisation is known to hurt calibration in chat LLMs ([Proskurina et al. 2024](https://arxiv.org/abs/2405.00632), [Zhong et al. 2025](https://aclanthology.org/2025.acl-long.1473)), but nobody has measured it for decision models. AgriVision becomes one safety-critical test case. Plan: ~9 weeks, arXiv preprint early (the field is three months old), then a workshop or TMLR.

## Shared rules

- **One repo:** [Bonevane/AgriVision-Agent](https://github.com/Bonevane/AgriVision-Agent) (private; ask Rafay for access). Old standalone repos are archived; don't work in them.
- **Folders:** `mobile-app/` (Rafay), `triage-model/` (Zain), `llm-compression/` (Danish). Each folder has its own README with setup steps and a `RESULTS.md`.
- **Branches:** one branch per task (`zain/triage-v1`), pull request into `main`, another member skims it before merge.
- **CI:** every push to `main` that touches `mobile-app/` runs `flutter analyze` and `flutter test` on GitHub Actions. Keep it green.
- **Big files:** model weights and datasets don't go in git. Datasets stay local (or a shared Drive folder); only final ONNX / LiteRT files the app bundles get committed.
- **Weekly check-in:** 15 minutes, each person answers: what's done, what's next, what's blocking. Results tables updated before supervisor meetings.
