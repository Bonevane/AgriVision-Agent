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
| -lite-text (62k vocab) | 1,179 | 2.77 GB | 1.89 GB | 22.2 | 1.26 s |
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

lt-nov128 (lite-text 62k vocab + strip verify/prefill_1024/drafter), 1,142 MB: GPU peak 1.87 GB,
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
