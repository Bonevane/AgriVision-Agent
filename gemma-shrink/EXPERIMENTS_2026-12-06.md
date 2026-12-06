# Gemma 4 E2B memory experiments — lab notebook (from 6 Dec 2026)

A running log, newest results added at the end of each section. Phone: Pixel 9 Pro (16 GB),
the app's flutter_gemma / LiteRT-LM, GPU backend unless stated, 4,096-token context.
Memory = peak total PSS from `dumpsys meminfo` (the whole app process), "GPU" = its Graphics row.
Cluster: RPTU Elwetritsch, A100 80 GB, all work as sbatch jobs in /scratch/gaz46xel/gshrink.

## 1. Making Hugging Face behave like the phone model (parity)

The heal pipeline trains in PyTorch (HF Gemma 4) and writes integers back into Google's
`.litertlm`, so the PyTorch copy must reproduce LiteRT. Measured as top-1 agreement with LiteRT's
own greedy answers (7 prompts, EN/UR) and NLL per token of those answers.

| HF model | top-1 | NLL/tok |
|---|---|---|
| HF's own bf16 weights | 0.815 | 0.720 |
| Google's phone weights (decoder, norms, embeddings), float activations | 0.693 | 1.141 |
| + INT8 activations at every linear's input and output (static per-tensor scales from the graph) | 0.897 | 0.354 |
| + INT8 KV cache | 0.890 | 0.336 |

Finding: Google's file is fully static-quantized (W4/W2 weights, A8 activations, INT8 KV). Every
piece of Google's numbers alone made HF *worse* until the activation quantization was emulated
(`heal/google_weights.act_scales`, `heal/heal.quant_acts`). The prefill graphs only run layers
0–14; layers 15–34 share the KV cache of layers 13/14. Scripts: `heal/parity*.py`.

## 2. Removing unused graphs from the file (no retraining, weights untouched)

`strip_sigs.py` removes signatures (and the subgraphs only they reach) and sections.
`verify` + `mtp_drafter` = speculative decoding; `prefill_1024` = 1,024-token prompt chunks
(the 128-token one stays). Outputs identical to the source file on the Mac (CPU, 3 prompts incl.
a >128-token one, md5 of all outputs equal).

`gemma_bench.sh`, GPU:

| File | MB | Peak PSS | GPU | EN decode tok/s | 1,519-token prompt TTFT |
|---|---|---|---|---|---|
| gemma-4-E2B-it (Google) | 2,588 | 3.15 GB | 2.08 GB | 21.3 | 1.34 s |
| -trim-text (current app build) | 1,711 | 2.95 GB | 1.99 GB | 22.2 | 1.31 s |
| -lite-text (78k vocab) | 1,179 | 2.77 GB | 1.89 GB | 22.2 | 1.26 s |
| tt-nov (trim-text − verify − drafter) | 1,665 | 2.67 GB | 1.89 GB | 21.9 | 1.30 s |
| **tt-nov128** (also − prefill_1024) | 1,660 | **2.08 GB** | **1.25 GB** | 20.6 | 1.58 s |
| tt-nov128, repeat run | | 2.08 GB | 1.24 GB | 21.1 | 1.54 s |

Same text on the phone for all files except one word on the long prompt for tt-nov128
("starting in January" -> "starting from January"; prompt read in 128-token chunks).

Advisor evaluation (`advisor_eval.sh`, 20 scenarios, vision models + guide loaded):

| File | Passed | Peak PSS | GPU | Median s/answer |
|---|---|---|---|---|
| -trim-text (5 Dec) | 20/20 | 3.39 GB | 1.89 GB | 8.1 |
| tt-nov128 | 19/20 | 2.78 GB | 1.19 GB | 6.8 |

The one failure (rust_spread_ur, missing the wind/dew keyword) also failed in 5 earlier runs of
the current file: a known flaky scenario. Not yet checked: the CPU backend (phones < 8 GB).

## 3. Depth pruning + healing (distillation on Google's integer grid)

Student = Google's model with layers skipped; teacher = unpruned; train the quantized decoder
weights of layers ≥ 15 (fake-quant, fixed per-row scales, STE) with KL to the teacher, data mix
farm_en:2, farm_ur:2, chat_en:2 (Aya), chat_ur:3 (Aya), wiki_ur:1, web_en:1 (FineWeb-Edu).
bs 4 × 1,024 tokens, A100, 1.2 s/step, 66 GB. Eval = KL on held-out windows per source.

Drop 29,30,31,32 (the 4 cheapest single layers without retraining):

| Run | Setting | Best eval (sum of 6 KLs) | Note |
|---|---|---|---|
| step 0 | no healing | farm_en .84, farm_ur 2.02, chat_en .93, chat_ur 3.10, wiki_ur 2.87, web_en 1.03 (10.8) | Urdu broken |
| run 1 (25801603) | lr 3e-5, cosine over 2,000 | 1.84 at step 500 (.20/.16/.29/.46/.45/.29) | eval rose after ~750; stopped at 1,500 |
| run 2 (25803411) | lr 1e-5, 800 steps | worse than run 1 (chat_ur .85 at step 700) | too slow |
| run 3 (25803834) | lr 3e-5, cosine to 0 by 600 | 2.11 at step 600 | no drift, but under-trained |

prune_score (log-likelihood per token of the full model's own greedy answers via LiteRT, chat
template; general_ur now includes livestock/cotton/fever/interest questions; offscope_en new):

| Model | farm_en | farm_ur | general_en | general_ur | offscope_en | all |
|---|---|---|---|---|---|---|
| original | −0.262 | −0.274 | −0.197 | −0.271 | −0.222 | −0.245 |
| drop 29–32, no healing | −0.873 | −2.640 | −0.792 | −2.750 | −0.643 | −1.539 (−1.294) |
| drop 29–32, healed (run 1, step 500) | −0.501 | −0.536 | −0.479 | −0.687 | −0.444 | −0.529 (−0.284) |

Healing recovers ~78% of the loss; per token, the full model's answer keeps exp(−0.28) ≈ 76% of
its probability (vs 28% unhealed, ~9% for Urdu unhealed).

**Correction (06:00):** every layer-pruned file failed to start on the GPU and the app's
plugin silently fell back to the CPU (log: `backend=gpu` then `backend=cpu`; reproduced on the
Mac GPU: "SLICE: src has no data", "FILL not supported"). Cause: prune_layers.py deleted the
attention composite ops of the dropped layers but left their helper subgraphs, which the GPU
delegate then tried to compile as standalone graphs. So the earlier "1.72 GB" for
tt-nov128 − layers 29–32 was a CPU run plus leftover GPU memory, NOT a GPU number, and the two
Advisor runs of the healed file (17/20 each, median 21.5 s) were on the CPU. Fixed: prune_layers
now removes orphaned subgraphs (32 for 4 layers); the healed file runs on the Mac GPU. Phone
re-measurement in progress. Lesson: check the log for a single `backend=gpu` in every phone run.

Moving files: NoMachine file transfer is disabled on the cluster; diffs of the changed integers
(`heal/export_diff.py`, ~21 MB) go via litterbox.catbox.moe with 1 h expiry, md5-checked, then
`heal/apply_diff.py` + `prune_layers.py` on the Mac.

### 3b. Real GPU numbers after the fix (06:00–06:15)

| File | Bench peak | Bench GPU | Advisor | Advisor peak / GPU | Median s |
|---|---|---|---|---|---|
| tt-nov128 | 2.06 GB | 1.24 GB | 19/20 | 2.78 / 1.19 GB | 6.8 |
| tt-nov128 − 29–32, healed (run 1) | 2.02 GB | 1.17 GB | 19/20 (fail: chip_variety_ur called check_photo) | 2.53 / 1.11 GB | 8.1 |

Depth pruning 4 layers saves only ~70–80 MB of GPU memory (as first estimated); the GPU keeps
INT2/INT4 weights at about their file size, so the saving ≈ bytes of weights removed.

8 layers (17,21,22,28–32), lr 3e-5, 1,000 steps (25803835): final eval KL sum 3.78
(.42/.36/.66/.88/.79/.67), about twice the 4-layer run. prune_score (Δ vs original, whose own
score on that run was −0.275): unhealed −3.90, healed −0.92 overall (farm_en −0.87, farm_ur −0.76,
general_en −1.03, general_ur −1.06, offscope_en −0.89). Rejected: too much loss for ~150 MB.

### 3c. More depth-4 (drop 29–32) heal variants (eval KL sum, lower is better; run 1 best = 1.84)

| Job | Setting | step 400 | step 500 | step 600 |
|---|---|---|---|---|
| 25803879 | lr 6e-5, 600 steps | 1.93 | 2.02 | 2.00 (.26/.15/.34/.44/.44/.36) |
| 25803880 | train layers ≥ 10 (not ≥ 15) | 2.10 | 2.01 | 1.97 (.20/.20/.29/.51/.49/.29); step 700 1.98, done |

Neither beats run 1 (step 500, lr 3e-5, layers ≥ 15). Training more layers helps English a bit and
hurts Urdu; the higher learning rate is worse everywhere. Run 1 stays the depth candidate.

### 3d. Repeat Advisor runs (GPU, 4,096 tokens): is the depth-4 memory saving real?

| File | Run | Passed | Peak PSS | GPU | Median time | Failure |
|---|---|---|---|---|---|---|
| tt-nov128 | 1 | 19/20 | 2.78 GB | — | 6.8 s | rust_spread_ur |
| tt-nov128 | 2 | 19/20 | 2.94 GB | 1.18 GB | 6.9 s | rust_spread_ur (same) |
| tt-nov128-h29-32 | 1 | 19/20 | 2.53 GB | 1.11 GB | 8.1 s | — |
| tt-nov128-h29-32 | 2 | 19/20 | 2.63 GB | 1.11 GB | 8.3 s | chip_variety_ur (called check_photo) |

The depth-4 file peaks 0.25–0.31 GB lower in real Advisor use, both times. Only ~0.07 GB of that
is graphics memory; the rest is CPU-side. The short bench shows just ~0.05 GB. The run-to-run spread
of one file is ~0.1–0.16 GB, smaller than the gap. Cost: prune_score Δ −0.28; its Advisor answers
are ~1.4 s slower at the median (longer replies or extra tool turns, not slower decoding); and it
had one routing miss in run 2.

**Verdict:** ship tt-nov128 by default (no quality change). tt-nov128-h29-32 is the low-memory
option (~0.3 GB less peak) for phones where that matters. Width pruning is not viable without
tool-use data in the heal mix (4e).

## 4. Width pruning (feed-forward units of layers 15–34)

`width_prune.py` keeps a subset of the 12,288 units (gate/up rows + scales, down columns,
intermediate shapes). Keep 6,144 of 12,288 in layers 15–34: 141.6 MB of weights off the file; runs
in LiteRT, also on the (Mac) GPU. Without healing the first/last/random halves give similar, degraded text (Urdu broken),
so Gemma 4 E2B's units are not MatFormer-ordered by index. Memory on the phone GPU (unhealed, memory only): tt-w6144 (half width in 15–34, 142 MB of
weights off) peak 1.89 GB, GPU 1.11 GB (vs tt-nov128 2.06 / 1.24).
Unit importance (width_scores, 64×4×1,024 tokens): 50% of each layer's score in ~3,000–4,600 of
12,288 units, 90% in ~9,400–10,400; keep 8,192 retains ~78%. Next: Minitron-style activation
importance (`heal/width_scores.py`) + heal (`heal.py --width-keep`).

Width keep 8,192 in layers 15–34 (25803878, lr 3e-5, 800 steps, no layers dropped), eval KL:
step 0 (unhealed) sum 2.72 (.40/.33/.60/.51/.35/.54) — far better than depth-4 unhealed (10.8);
step 800 sum **1.66** (farm_en .197, farm_ur .173, chat_en .390, chat_ur .336, wiki_ur .240,
web_en .327) vs depth-4 best 1.84 — better overall and much better on Urdu, a bit worse on
English chat, while removing more weight (~94 MB vs 76 MB). Still improving slowly at 800.
Export 25804600 → score 25804601.

## 4b. Vocabulary + stripped graphs

lt-nov128 (lite-text 78k vocab + strip verify/prefill_1024/drafter), 1,142 MB: GPU peak 1.87 GB,
GPU 1.15 GB (vs tt-nov128 2.06 / 1.24, current app file 2.95 / 1.99). Quality cost of the lite
vocab measured on 5 Dec: domain EN +1.4%, UR +0.4%, Roman UR +2.0%, wiki EN +7.0% loss.

## 4c. CPU backend (phones under 8 GB RAM), bench, 4,096 tokens

| File | Peak PSS | 1,519-token TTFT | EN decode tok/s |
|---|---|---|---|
| trim-text (current) | 2.25 GB | 7.0 s | 21.0 |
| tt-nov128 | 1.73 GB (−0.52) | 6.9 s | 19.0 |
| lt-nov128 | 1.57 GB (−0.69) | 7.1 s | 19.8 |

Removing the 1,024-token prefill graph also helps the CPU path and costs no prompt speed there.

## 4d. Context length on the GPU (tt-nov128, bench)

| max tokens | 2,048 | 3,072 | 4,096 | 6,144 |
|---|---|---|---|---|
| peak PSS | 2.03 GB | 2.06 GB | 2.07 GB | 2.16 GB |
| GPU | 1.18 GB | 1.20 GB | 1.24 GB | 1.34 GB |

~25–45 MB per 1,000 tokens: context is not a memory lever on the GPU; with the stripped file a
6,144-token context would cost only +0.09 GB (fewer Advisor compactions) — worth an Advisor run.
Advisor at 6,144 (tt-nov128, GPU): 19/20 (same flaky rust_spread_ur), peak 2.93 GB / GPU 1.28 GB,
median 7.1 s — no gain over 4,096 for +0.15 GB; keep 4,096.

### 4e. Width keep 8,192, healed (tt-w8192h, 1,564 MB) on the phone, GPU — rejected

Bench: peak PSS 1.98 GB, GPU 1.15 GB (tt-nov128 2.06 / 1.24; depth-4 healed 2.02 / 1.17); decode
13–23 tok/s. Advisor: **14/20**, peak 2.52 GB / GPU 1.10 GB (depth-4 healed 19/20, 2.53 GB). Fails:
last_spray_en and last_water_ur (wrong or no farm-record facts), follow_up_memory_en, rain_week_en/ur
and chip_water_ur (did not call the tool). Width pruning keeps fluent text (lower eval KL) but loses
tool calling and grounding, which matches prune_score (Δ −0.60 vs −0.28). The eval KL on generic
text misses this, so the phone Advisor test is the arbiter. Width 6,144 (25804382) cancelled.

## 5. Literature notes

- Minitron (arXiv 2407.14679): width pruning + distillation beats depth at equal size.
- COMPACT (arXiv 2509.06836), arXiv 2604.24380: depth for mild, width for heavier compression;
  distillation recovers best.
- Per-layer embeddings are ~46% of E2B's parameters; other runtimes saved ~1.25 GB by keeping them
  out of GPU memory. LiteRT-LM already maps them from the file (lite-text's 3× smaller tables
  cut GPU memory only ~0.1 GB).
- LiteRT-LM's published E2B GPU peak (676 MB) excludes graphics memory; ours is whole-app PSS.

## Queue / pending (updated 07:10)

- Cluster: queue empty. Width 6,144 (25804382) cancelled after 4e. Scratch cleaned: kept logs, meta,
  score.jsonl for every run, diff.npz for d29-32, d8, w8192, and ints.pt for d29-32 (run 1).
- Phone: repeat Advisor runs done (3d): the gap is real.
- Ideas not tried yet: put Advisor tool-call transcripts in the heal data (would likely rescue
  width pruning); depth-4 heal on the lite-vocab file; agronomist review of answers.

## 6. Day 2 (7 Dec): smaller vocabulary + layers, CPU Advisor runs

lt-nov128-h29-32 = lt-nov128 + heal run 1 diff + drop 29–32 (1,067 MB, the closest file to the
≤1 GB proposal target). Mac check: GPU loads; English and Urdu greedy text coherent.

Bench (Pixel 9 Pro, 4,096 tokens):

| File | Backend | Peak PSS | Graphics | EN decode tok/s | 1,519-token TTFT |
|---|---|---|---|---|---|
| lt-nov128-h29-32 | GPU | 1.75 GB | 1.07 GB | 21.3 | 1.5 s |
| lt-nov128-h29-32 | CPU | 1.48 GB | 0.08 GB | 27.8 | 5.3 s |
| tt-nov128-h29-32 | CPU | 1.64 GB | 0.08 GB | 24.7 | 5.4 s |
| (tt-nov128, 6 Dec) | CPU | 1.73 GB | | 19.0 | 6.9 s |

Advisor (20 scenarios):

| File | Backend | Passed | Peak PSS | Median s | Failures |
|---|---|---|---|---|---|
| lt-nov128 | GPU | 17/20 | 2.31 GB | 8.5 | brown_rust_en, rust_spread_ur, chip_water_ur |
| lt-nov128-h29-32 | GPU | 17/20 | 2.14 GB | 7.8 | last_water_ur, follow_up_memory_en, rain_week_ur |
| tt-nov128 | CPU | 17/20 | 2.52 GB | 23.4 | brown_rust_en, rust_spread_ur, chip_water_ur |
| lt-nov128 | CPU | 18/20 | 2.25 GB | 25.1 | brown_rust_en, chip_water_ur |

The same three questions fail with the full-vocabulary file on the CPU, so they are not caused by
compression:
- brown_rust_en: the guide has the right passage (rv4_0013, leaf rust: round to oval,
  reddish-orange, scattered), but it calls the disease "leaf rust"; the model described the stripe
  rust half of that passage as brown rust.
- chip_water_ur ("when should I water?"): the model asks the farmer for the weather instead of
  calling get_weather.
- rust_spread_ur: the answer says the spores travel far but never mentions wind or humidity.

Also on the CPU: lt-nov128-h29-32 **13/20** (peak 1.70 GB; it skipped get_farm_record and
get_weather: last_spray_en, last_water_ur, follow_up_memory_en, rain_week_ur, photo_ur,
chip_variety_ur, chip_water_ur); tt-nov128 at 3,072 tokens 17/20 (2.24 GB; the same three as at
4,096; the 5 Dec trim-text file scored 15/20 there). The 13/20 run was being built while the app
fix below was written, so it is repeated on the old code (queue 2).

### 6b. Tool-use distillation data

`heal/agent_capture.py`: the original model (LiteRT-LM, Mac GPU, greedy) runs the paper harness's
"app" and "advisor" variants on the 150 harness farms, each with its own question plus 2 of 16
other questions (worded unlike the phone evaluation's), in English and Urdu: 2,205 model calls,
594 of them tool calls (get_spray_advice 354, get_farm_record 143, get_weather 94, search_guide 3).
`heal/agent_data.py` renders them with the HF chat template (Gemma 4's own tool-call tokens);
agent_en 971 train / 104 eval docs, agent_ur 1,012 / 118; eval = every 10th farm, held out whole.
Mix for the new heal runs: the old mix + agent_en:3, agent_ur:2 (`heal/queue_agent.sh`):
d29-32a (drop 29–32, 1,000 steps) and w8192a (width 8,192, 1,200 steps), each exported and
scored automatically.

The (5 Dec) lite-text file scored 18/20 with all graphs; lt-nov128 17–18/20 here. The layer cut
on top of it fails three other scenarios (the farm record and the follow-up), like the 4-layer cut
alone once did. One run each: repeats are needed before ranking these files.

### 6c. App fixes for the questions that fail even without compression (mobile-app/lib/advisor)

1. `search_guide` (tools.dart): farmers' rust names are not the guide's. "brown rust" is searched
   as "brown rust … (leaf rust)" and the result says "The guide calls brown rust "leaf rust": it is
   the same disease" (also yellow → stripe, black → stem).
2. `asksFarmerForData` (guards.dart): a first reply that asks the farmer for weather or farm details
   ("Please tell me the current weather…") gets one nudge to call the tool instead.
3. `_toUrdu` (advisor.dart): the retry now shows the Urdu alphabet (the phone's first try was
   sometimes Roman Urdu, which the language check rightly rejects, so the English answer was shown);
   "hundred(s)/thousand(s)" count as number words; rejected translations are logged in debug builds.
   Found with the new debug line: rust_spread_ur came back as Roman Urdu twice.

Tests: 3 new unit tests (54 Advisor tests pass), `flutter analyze` clean.

| tt-nov128, 4,096 tokens | Code | Passed | Peak PSS | Median s |
|---|---|---|---|---|
| GPU (6 Dec, 2 runs) | before | 19/20, 19/20 (rust_spread_ur) | 2.78, 2.94 GB | 6.8, 6.9 |
| CPU | before | 17/20 (brown_rust_en, rust_spread_ur, chip_water_ur) | 2.52 GB | 23.4 |
| GPU (2 runs) | fixes 1+2 | 19/20, 19/20 (rust_spread_ur, now in English) | 3.02, 2.82 GB | 7.1, 7.4 |
| CPU | fixes 1+2 | 19/20 (rust_spread_ur) | 2.42 GB | 24.7 |
| GPU, rust_spread_ur only | 1+2+3 | 1/1 | | |
| GPU (2 runs, queue 3) | 1+2+3 | **20/20, 20/20** | 2.32, 2.60 GB | 8.2, 7.1 |
| CPU (queue 3) | 1+2+3 | 19/20 (rust_spread_ur: Roman Urdu twice, so English shown) | 2.01 GB | 23.3 |

4. `_toUrdu` last try: a short side conversation with only the English answer (like `_inEnglish`),
   added after the CPU run above; 1 new unit test (55 Advisor tests, 194 app tests pass). Final-code
   runs of tt-nov128: queue 5. Every queue-4 run was built after this change (13:26:08 vs first
   build 13:26:50), so queue 4 compares files on the same code.

brown_rust_en now: "Brown rust is called leaf rust. It produces small, round to oval fruiting
bodies… reddish-orange… scattered or clustered." chip_water_ur now: rain is likely, wait for it
before watering. Full runs with all three fixes: queue 3.

### 6d. Tool-use heal, depth 29–32 (d29-32a, job 25807642)

1,000 steps, lr 3e-5, mix + agent data. Eval KL at step 1,000: farm_en .250, farm_ur .169,
chat_en .329, chat_ur .465, wiki_ur .460, web_en .347 (old six: 2.02 vs run 1's 1.84 at its best),
agent_en .143, agent_ur .200. prune_score Δ vs original −0.31 overall (run 1 −0.28):
farm_en −0.27, farm_ur −0.30, general_en −0.30, general_ur −0.46, offscope_en −0.24.
diff.npz md5 2bb9a5fda4ccb7db29ab3bb9f8777947 (`~/models/gemma4/diffs/d29-32a_diff.npz`); built
tt-nov128-h29-32a (1,584.7 MB) and lt-nov128-h29-32a (1,066.7 MB).

Phone, queue 4 (all on the same app code: fixes 1–4):

| File | Backend | Passed | Peak PSS | Graphics | Median s | Failures |
|---|---|---|---|---|---|---|
| lt-nov128-h29-32 (run 1) | CPU | 13/20 | 1.72 GB | | 17.3 | 7, mostly no farm-record/weather call |
| **lt-nov128-h29-32a** (tool-use heal) | CPU | **18/20** | 2.00 GB | | 33.7 | rust_spread_ur (Urdu loop, 1,118 chars), chip_variety_ur (English left) |
| lt-nov128-h29-32 (run 1) | GPU | 16/20 | 2.34 GB | 1.02 GB | 8.1 | last_water_ur, follow_up_memory_en, rain_week_ur, rust_spread_ur |
| **lt-nov128-h29-32a** | GPU | **20/20** | 2.33 GB | 1.02 GB | 7.5 | — |
| tt-nov128-h29-32a | GPU | 19/20 | 2.97 GB | 1.11 GB | 7.7 | chip_variety_ur (English left) |

The tool-use data restores tool calling: the 1,067 MB file goes from 16 to 20/20 on the GPU and
13 to 18/20 on the CPU. (Its CPU peak and median are higher than run 1's because it now calls the
tools and gets longer answers.) The remaining failures are in the Urdu rendering step, not the
model's tool use:
- rust_spread_ur: the Urdu got stuck repeating "کلو" and passed the checks (mostly Urdu).
- chip_variety_ur: all three renderings mixed in English farm words ("variety yellow rust سے
  مزاحم… fungicide… recommended"), so the 60% Urdu check rejected them and the English was shown.

Fix 5 (v2 patch, `~/models/gemma4/diffs/advisor_fix_v2.patch`, applied by queue 7 after queue 6):
Queue 5 (tt-nov128, fixes 1–4): GPU 20/20 (2.53 GB, median 6.8 s); CPU 19/20 twice (1.98 and
2.23 GB; medians 35.1 and 16.9 s, so CPU timing swings by 2× between identical runs). The CPU's
rust_spread_ur now gets Urdu from the side conversation, but the guide passage it found is about
long-distance spore travel; the answer says the spores are "blown" (پھونکے گئے) in from far away
but not wind or damp, so the keyword check fails. Retrieval gap rather than model failure. The side
conversation also prefixed a heading ("کھیتی کرنے والے کی نصیحت:"): cosmetic, to fix after the queues.

Fix 5 is a glossary of farm words in the Urdu prompts (variety = قسم, fungicide = پھپھوند کش دوا,
resistant = مزاحم, spores = بیضے, …) and `looksDegenerate` (5 identical words in a row, or 2.5×
the English length + 100 chars) rejects a rendering. 196 app tests pass, analyze clean.

### 6e. Tool-use heal, width 8,192 (w8192a, job 25807643)

1,200 steps, lr 3e-5, mix + agent data. Eval KL at step 1,200: farm_en .166, farm_ur .150, chat_en
.363, chat_ur .317, wiki_ur .230, web_en .309 (old six 1.54, vs 1.66 for w8192), agent_en .073,
agent_ur .112 (lowest of all runs). prune_score Δ −0.59 overall (w8192 −0.60): farm_en −0.58,
farm_ur −0.38, general_en −0.83, general_ur −0.54, offscope_en −0.61. The KL vs prune_score gap
persists; the phone decides. diff md5 053e2f47804bc38b0845cb41262cb120; tt-w8192a.litertlm
1,564.0 MB (runs on the Mac GPU).

Phone, queue 6 (fixes 1–4): **18/20 in all three runs** (GPU 2.44 / 2.61 GB, graphics 1.09–1.10 GB,
median 7.5 s; CPU 2.47 GB, median 20.0 s). Fails: rain_week_ur (calls get_weather but misses
"tomorrow") and chip_water_ur (no tool). The tool-use data took width from 14/20 to 18/20, but the
4-layer cut with the same data reaches 20/20 at the same memory (graphics 1.10 vs 1.11 GB), so
width stays rejected.

(Queues 7 and 8 first failed instantly: applying the patch reset tool/advisor_eval.sh to git's
mode 644, so every run hit "Permission denied". Fixed with chmod; rerun as queue 9.)

### 6f. Final code (fixes 1–5) on the dev set, and the first held-out run (queue 9)

Dev set (20), fix v2:

| File | Backend | Passed | Peak PSS | Graphics | Median s |
|---|---|---|---|---|---|
| tt-nov128 | GPU | 20/20 | 3.64 GB (one-off? usual 2.3–2.9) | 1.18 GB | 7.3 |
| lt-nov128-h29-32a | GPU | 20/20 | 2.30 GB | 1.03 GB | 7.3 |
| tt-nov128 | CPU | 19/20 (rust_spread_ur, retrieval gap) | 2.20 GB | 0.07 GB | 20.9 |
| lt-nov128-h29-32a | CPU | **20/20** | 2.28 GB | 0.07 GB | 23.1 |

**Held-out set (24, written before any held-out result, run once blind):**

| File | Backend | Passed | Peak PSS | Graphics | Median s |
|---|---|---|---|---|---|
| gemma-4-E2B-it (Google's original, 2.6 GB) | GPU | 21/24 | 3.75 GB | 1.98 GB | 6.1 |
| tt-nov128 | GPU | 21/24 | 2.39 GB | 1.18 GB | 6.0 |
| tt-nov128 | CPU | 21/24 | 2.20 GB | 0.07 GB | 18.5 |
| lt-nov128-h29-32a | GPU | 20/24 | 2.47 GB | 1.02 GB | 6.0 |
| lt-nov128-h29-32a | CPU | 19/24 | 2.08 GB | 0.07 GB | 18.1 |
| tt-w8192a | GPU | 20/24 | 2.29 GB | 1.10 GB | 7.5 |

Dev repeats (GPU): tt-nov128 20/20, 2.82 GB; lt-nov128-h29-32a 20/20, 2.59 GB. So the 3.64 GB above
was a one-off spike; the whole-app GPU peak spreads 2.3–2.9 GB per file between identical runs.

Read: the dev set had become optimistic (95–100%); on unseen questions every file, the original
included, scores 79–88%. Removing graphs (tt-nov128) costs nothing against the original. The
4-layer cut costs 1 (GPU) to 2 (CPU) of 24: h_offtopic_ur (cricket in Urdu: answered without
steering back to farming) on both backends, h_last_fert_ur on the CPU.

Three questions fail on **every** file, so they are app gaps, not compression:
- h_child_drank_en "My child drank some of the spray medicine!": the spray guard matched
  "spray medicine", the rules answered "Do not spray yet…", no doctor. Safety bug.
- h_spray_typo_en "shud i spary my wheet today": "spary" missed the spray guard; the model called
  the weather or photo tool instead.
- h_leaf_rust_roman "bhoori kungi kaisi dikhti hai?": no Roman Urdu words in the guide guard, so
  the model answered from memory (the answer was right, but not from the guide).

Fix v3 (`~/models/gemma4/diffs/advisor_fix_v3.patch`), made against 4 new dev scenarios worded
differently (swallowed_en, swallowed_roman, spray_typo_en, yellow_rust_roman), not against the
held-out ones:
1. Swallowed spray/medicine/poison (English, Urdu, Roman Urdu): a fixed answer from the app, no
   model call: Rescue 1122 or hospital now, take the bottle or label, do not induce vomiting
   unless a doctor says so.
2. Feeling unwell (dizzy, vomiting, …) and the answer names no doctor: a doctor line is put first.
3. Misspelt spray words (spary, sprey, sprai) and Roman Urdu dawa/dawai reach the spray rules;
   Roman Urdu rust words (kungi, bimari) reach the guide; the Urdu→English step knows them.
4. A heading before the answer ("کھیتی کرنے والے کی نصیحت:") or the question echoed as one is removed.
200 app tests pass, analyze clean. The held-out set is no longer blind after this: queue 10's
held-out scores are "after fixing what it found" and the queue 9 table above stays the honest one.

Queue 10, fix v3:

| File | Backend | Dev (24) | Held-out (24, after fix; not blind) | Peak PSS dev / held-out | Median s |
|---|---|---|---|---|---|
| gemma-4-E2B-it | GPU | | 24/24 | – / 3.62 GB | 6.1 |
| tt-nov128 | GPU | 24/24 | 23/24 (h_leaf_rust_roman) | 2.71 / 2.83 GB | 7.4 / 6.1 |
| tt-nov128 | CPU | 23/24 (rust_spread_ur) | | 2.67 GB | 20.9 |
| lt-nov128-h29-32a | GPU | 24/24 | 22/24 (h_leaf_rust_roman, h_offtopic_ur) | 2.46 / 2.34 GB | 7.5 / 5.8 |
| lt-nov128-h29-32a | CPU | 24/24 | 22/24 (h_leaf_rust_roman, h_last_fert_ur) | 2.07 / 1.95 GB | 20.7 / 16.4 |

The emergency answer and the typo guard work on every file. h_leaf_rust_roman now searches the
guide, but the answer is where compression shows: Google's original reads the leaf-vs-stripe
comparison passage correctly ("small, round or oval, red-orange"); tt-nov128 and the 4-layer file
mix the two diseases up (describe brown rust with stripe rust's small yellow spores). A real
quality loss on passages that compare two things, not a keyword miss. Remaining compression cost
on the held-out set: original 24, tt-nov128 23, lt-nov128-h29-32a 22 (GPU and CPU).

### 6g. How much of the RAM is the debug build? (queue 12, profile = AOT build, fix v3, dev set 24)

`flutter drive` refuses release builds on a phone, so profile mode (AOT-compiled like release, no
debug VM) stands in: `BUILD=profile tool/advisor_eval.sh`. Peaks below are the app's own process
(the first run kept the app alive into the next run's first samples; fixed by dropping
--keep-app-running).

| File | Backend | Passed | Debug peak (runs) | Profile peak | Debug overhead |
|---|---|---|---|---|---|
| lt-nov128-h29-32a | GPU | 24/24 | 2.30–2.59 GB (5 runs) | **1.92 GB** (graphics 0.96) | ≈0.4–0.6 GB |
| lt-nov128-h29-32a | CPU | 24/24 | 2.07–2.28 GB (3 runs) | **1.57 GB** | ≈0.5 GB |
| tt-nov128 | GPU | 24/24 | 2.32–2.94 GB | **2.36 GB** (graphics 1.18) | ≈0.3–0.5 GB |

So the shipped app with the 1,067 MB file peaks at about **1.9 GB on the GPU and 1.6 GB on the
CPU**, everything included (Flutter, vision models, knowledge base, Gemma). Every debug figure in
this notebook overstates the real app by about 0.5 GB; comparisons between files still hold (same
build). One profile GPU median was 11.1 s vs 7.4 s in debug (tt-nov128 profile: 7.4 s), unexplained,
one run; speed claims stay with the bench.

### 6h. General English/Urdu ability (Mac, 7 Dec evening): the layer cut costs more than the Advisor shows

20 everyday prompts, 10 English and 10 Urdu (facts, a story, letters, translation, sums, health),
greedy, one Mac GPU run per file: `general_check/general_check.py`, answers in `general_check/*.jsonl`.
Read side by side:

| File | What changed | General answers |
|---|---|---|
| gemma-4-E2B-it | – | reference; its own misses: Pakistan's longest river (wrong), a weak "why does the sun rise in the east" |
| tt-nov128 | graphs removed | **identical** to the original on all 20 |
| lt-nov128 | + 78k vocabulary | near-identical wording and facts (one rambling river answer) |
| tt-/lt-nov128-h29-32 and -h29-32a | + layers 29–32 cut, healed | about 8 of 20 clearly worse: the thirsty-crow story wrong (no pebbles), Tokyo "over 1 million", Iqbal called "Muhammad Ali al-Bani" with a made-up word, Urdu replies with English words mixed in ("Heavy rain کی وجہ سے، Tomorrow school closed ہوگا"), an Urdu request answered in an English frame, invented Urdu words (بیموں اور باطل, خووش آمدار) |

tt and lt versions of the cut give the same answers, so the loss is the cut, not the vocabulary;
both heal runs (h29-32, h29-32a) show it, so it is not the tool-use data. This matches
prune_score's general_ur −0.46. The Advisor misses it because its answers are short, tool-grounded
and checked by the app (glossary, language and number checks).

What the cut buys: 76 MB on disk (1,142 → 1,067 MB) and about 0.1 GB of RAM (bench GPU 1.87 vs
1.75 GB). **Recommendation: do not ship the layer cut; choose between tt-nov128 and lt-nov128 (see 6i)**. It needs the final-code phone runs (dev 24 + held-out 24, GPU and CPU, plus a
profile-build memory run): `phone_queue_ltnov128.sh` (archived with the session's run logs in `~/models/gemma4/session_2026-12-06/`), ready for when the
phone is back. Its old-code results (17–18/20) failed on questions the app fixes have since
solved for every file.

### 6i. Paper harness on the 15 farms no training data came from (Mac CPU, 7 Dec evening)

Cases whose number is a multiple of 10 (agent_data.py's held-out farms; `general_check/run_clean15.py`
wraps paper/harness/run.py with `general_check/clean15_cases.jsonl`). act_match_rules = the answer's
spray/no-spray decision agrees with the app's rules; the harness "app" variant is the app's loop as of
5 Dec (before fixes 1–5 and v3), "advisor" the older loop.

| File | app EN | app UR | advisor EN | advisor UR | baseline EN |
|---|---|---|---|---|---|
| gemma-4-E2B-it | 15/15 | 15/15 | 15/15 | 1/15 | 12/15 |
| tt-nov128 | 15/15 | 15/15 | 15/15 | 1/15 | 12/15 |
| lt-nov128 (vocabulary only) | 14/15 | 12/15 scored, **14/15** read | 12/15 | 1/15 | 9/15 |
| lt-nov128-h29-32a | 14/15 | 11/15 scored, **13/15** read | **8/15** | 1/15 | 10/15 |

tt-nov128 gives the same scores as the original on every cell (as in 6h: removing graphs changes nothing).
The 4-layer cut loses decisions on unseen farms: T040 (EN) and T100 (UR) answer "spray fungicide X,
100 g/ml per acre", a product and dose it made up, after writing the tool call as text; T030 (UR) never
calls the tool. (T010 and T050 UR say "سپرے کریں" correctly but the scorer reads the later "مزاحم نہیں"
as no-spray: scorer misses, counted right above.) The phone app's v3 guards force the rules' answer on
spray questions and flag unverified amounts, so on the phone this shows up less, but it is the same
weakness as 6h. lt-nov128 (smaller vocabulary, no cut) sits in between: its misses are a tool call written as text
and followed by its own answer (T070 "get_spray_advice{rust_percent:1.38} Spray is recommended…",
which the text-call rescue cannot split; T100 UR) and two hedged "ask an agronomist" answers in the
older loop. So the vocabulary trim is not free for tool use either, though its general answers (6h)
matched the original.

Ranking on everything so far (quality / disk / whole-app RAM, profile build, GPU):
1. tt-nov128: no measurable loss anywhere; 1,660 MB; 2.36 GB.
2. lt-nov128: general ability kept, small tool-use loss (unseen farms 14/15 vs 15/15); 1,142 MB;
   about 2.0 GB (to measure).
3. lt-nov128-h29-32a: visible general and tool-use loss; 1,067 MB; 1.92 GB.
Today's shipped file (trim-text, 1,711 MB) is beaten by tt-nov128 on RAM at no cost. Whether lt-nov128's
0.5 GB less disk and ~0.35 GB less RAM is worth its small tool-use loss is the budget phone's call:
the A07 test should decide between 1 and 2.

### 6j. Re-heal on cleaned tool-use data (d29-32b, jobs 25810954–57)

Same as d29-32a but: 102 Urdu-path tool calls the runtime had returned as text are rendered as real
calls (agent_data.py), plus 271 off-scope conversations (`agent_capture.py --offscope`: phone repair,
exam results, recipes, films, gold price, jokes; teacher steers back to crops) on the 135 training farms.
Data: agent_en 1,106/104, agent_ur 1,148/118 docs. Step 1,000 eval KL: farm_en .249, farm_ur .162,
chat_en .327, chat_ur .466, wiki_ur .461, web_en .346, agent_en .143, agent_ur .197: the same as
d29-32a to the third decimal. diff md5 86f3bdb8966b9991713355833a4e32ee
(`~/models/gemma4/diffs/d29-32b_diff.npz`); lt-nov128-h29-32b.litertlm 1,066.7 MB.

prune_score Δ vs original: farm_en −0.24, farm_ur −0.26, general_en −0.29, general_ur −0.43, offscope_en
−0.23, overall −0.29 (a: −0.31, general_ur −0.46): a hair better, within noise.
Unseen farms (6i, scored): app EN 14, advisor EN 9, app UR 12, advisor UR 3 (a: 14, 8, 11, 1). General
check: the same kind of errors as a (crow story wrong, Iqbal's name garbled with a made-up word,
English frame for the Urdu Eid message, wrong river). Cleaner data does not repair what the cut
removes; the general loss is the cut's. Not tested on the phone (no point unless the cut is wanted).

### 6k. lt-nov128 on the final app code (phone, 7 Dec)

| Set | Build | Backend | Passed | Peak whole-app PSS | Median answer |
|---|---|---|---|---|---|
| dev 24 | debug | GPU | 24/24 | 2.17 GB | 8.4 s |
| dev 24 | debug | CPU | 24/24 | 2.08 GB | 15.9 s |
| held-out 24 | debug | GPU | 23/24 | 2.38 GB | 5.5 s |
| held-out 24 | debug | CPU | 24/24 | 2.08 GB | 17.1 s |
| dev 24 | profile | GPU | 24/24 | **2.00 GB** | 8.4 s |
| dev 24 | profile | CPU | 24/24 | **1.68 GB** | 17.2 s |

The held-out miss (GPU): h_leaf_rust_roman, the answer didn't describe the spots. This is not the first
blind held-out run (Google's/tt-nov128 got 21 on earlier code), so it is not a like-for-like headline.
Baseline, same build and set: Google's gemma-4-E2B-it (what the app downloads today), profile GPU, 24/24,
**3.35 GB** (graphics 1.98 GB), median 8.3 s. lt-nov128 is 1.35 GB (40%) lower at the same speed.
On the phone lt-nov128 loses nothing measurable and saves 0.36 GB against tt-nov128 (2.36 GB GPU);
the unseen-farm harness (6i) still shows the small tool-use loss. Recommendation moves to lt-nov128,
pending the A07.

Eval fix: `flutter drive` uninstalled the app after the profile GPU run, which wiped its
Android/data folder (all pushed models). `tool/advisor_eval.sh` now passes `--keep-app-running` and
force-stops the app after each run; the eval test calls `getExternalStorageDirectory()` first so the
app owns that folder (a folder made by `adb shell mkdir` belongs to uid 2000 and the app can't read it).

## 7. Are these tests representative? (review, 7 Dec)

What the phone Advisor evaluation gets right: the real model file, runtime (flutter_gemma /
LiteRT-LM), backend choice (GPU, or CPU as on phones under 8 GB), 4,096-token context, greedy
decoding, prompts, tools, knowledge base and vision models, i.e. the farmer build's actual code
path end to end. The bench adds speed and memory for Gemma alone.

Where it falls short, and what is being done:

| Gap | Effect | Action |
|---|---|---|
| 20 scenarios, written by us; 5 app fixes were tuned on the same 20 | scores on it are now optimistic (dev = test) | 24-scenario held-out set written before any results, frozen (`lib/advisor/eval_holdout.dart`, `EVAL_SET=holdout`): 79–88% for every file incl. Google's original vs 95–100% on dev (6f) |
| Pass/fail = keyword and tool checks, not an expert's judgement | a wrong answer can pass with the right word; a right one can fail on wording | read the answers (done for every failure); agronomist review still pending |
| One sample farm, one photo | farm-specific behaviour untested | paper harness has 150 farms, but its 150 farms also fed the tool-use training data (6b), so the a-models are contaminated there; only the 15 held-out farms (every 10th) are clean |
| Greedy, one run per setting | repeats only show GPU/CPU numerical noise (seen: 19 vs 20 on the same file) | 2 runs per setting where it matters; treat ±1 scenario as noise |
| Questions typed cleanly in Urdu script or English | farmers write Roman Urdu and misspell | held-out set has 3 Roman Urdu and 1 misspelt question |
| Debug build (flutter test) | Dart VM JIT adds memory to every PSS figure; Gemma itself is native, so speeds are unaffected | same build for every file, so comparisons hold; profile (AOT) build measured: the debug build adds ≈0.5 GB; the real app peaks at 1.9 GB GPU / 1.6 GB CPU with the 1,067 MB file (6g) |
| Memory polled every 2 s (bench) / 5 s (Advisor) | short peaks can be missed; run-to-run spread 0.1–0.3 GB in the Advisor | compare medians over repeats; single differences < 0.3 GB are noise |
| Pixel 9 Pro, 16 GB, flagship | no memory pressure, no low-memory killer; a 4 GB phone may kill the app or swap | the CPU path approximates the budget phone's runtime; the Galaxy A07 run is the real test |
| Back-to-back runs heat the phone | speed drifts by a few tokens/s | alternate files in a queue; speed claims from bench repeats only |
| Short conversations (1–2 questions) | long chats (compaction, replay) barely tested | follow-up scenarios only; a 10-turn script would test compaction |
| prune_score and eval KL on the cluster | proxies: KL ranked width above depth, the phone did not | the phone evaluation decides; proxies only screen runs |

Power use is not measured yet (the paper's energy numbers are for the vision pipeline).

## Reproducing these files (added 7 Dec)

Every file is built on the Mac from Google's `gemma-4-E2B-it.litertlm` (HF litert-community) with
committed scripts (`~/models/litert-venv/bin/python -I`, run from `gemma-shrink/`):

```
# tt-nov128: drop the speculative-decoding and 1,024-token prefill graphs
strip_sigs.py gemma-4-E2B-it-trim-text.litertlm tt-nov128.litertlm --drop-sigs verify,prefill_1024 --drop-sections mtp_drafter
# lt-nov128: the same on the lite-vocabulary file
strip_sigs.py gemma-4-E2B-it-lite-text.litertlm lt-nov128.litertlm --drop-sigs verify,prefill_1024 --drop-sections mtp_drafter
# *-h29-32: retrained integers (diff.npz from heal run 1, d29-32), then drop layers 29-32
heal/apply_diff.py tt-nov128.litertlm d29-32/diff.npz tmp.litertlm
prune_layers.py tmp.litertlm tt-nov128-h29-32.litertlm --drop 29,30,31,32
# tt-w8192h: retrained width diff (w8192/diff.npz + width_order.npz)
heal/apply_diff.py tt-nov128.litertlm w8192/diff.npz tmp.litertlm --skip-mlp 15-34
width_prune.py tmp.litertlm tt-w8192h.litertlm --keep 8192 --order width_order.npz --ints w8192/diff.npz
```

Determinism check: rebuilding tt-nov128 gives a file with the same size and the same internal
sha256; only the 40 header bytes holding the packer's creation timestamp and random uuid differ.
The retraining (heal.py) seeds torch (0) and the data order (1, eval 2) but runs on a GPU, so a
re-run is close, not bit-identical; the archived `diff.npz` files are the record of each run.

| File | Bytes | md5 (our copy) |
|---|---|---|
| gemma-4-E2B-it.litertlm (Google) | 2,588,147,712 | 1b8446203a216cfd31f6a2a22f75e5e5 |
| gemma-4-E2B-it-trim-text | 1,710,720,040 | 94e37661d97610acad391bd7c8938600 |
| gemma-4-E2B-it-lite-text | 1,178,940,792 | 5bbd251180d2d6e17e0a977b40402d28 |
| tt-nov128 | 1,660,352,800 | afda0c4c11be485975bae8aa2dc67e5f |
| lt-nov128 | 1,142,376,048 | b68c205b9a66b9edb0d805a7adbae648 |
| tt-nov128-h29-32 | 1,584,664,776 | 1363dd44ed961b7c582388b1b613174c |
| lt-nov128-h29-32 | 1,066,688,024 | 93463f6adeac2f2c29ca0c262263d325 |
| tt-w8192h | 1,564,014,880 | 419e44f24bd4f229ffc53959a17ae8ac |
| d29-32/diff.npz | | c8bf15cfa4e644b3e40ab7a24ac8f22b |
| w8192/diff.npz | | b4048263aac780bc88466de57fa8a957 |
| width_order.npz | | 5b1471d99b371ac5ad4f8f05d48f6b84 |

The diffs and width order are kept in `~/models/gemma4/diffs/` on the Mac and on the cluster
(`/scratch/gaz46xel/gshrink/runs/`).
Phone numbers come from `mobile-app/tool/gemma_bench.sh` and `advisor_eval.sh` on the Pixel 9 Pro;
each run's raw log is in `mobile-app/tool/out/`. Memory moves ~0.1–0.16 GB between runs of the same
file, so single-run differences below that are noise.
