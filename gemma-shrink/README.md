# Shrinking Gemma 4 E2B for the app

Goal: a smaller `gemma-4-E2B-it.litertlm` that the farmer app downloads and runs, giving the same
advisories. This is separate from Danish's compression research (`llm-compression/`); this folder
is about the file the app ships.

## Where the 2,588 MB goes (read from the file header, no download)

`lpeek.py` reads the `.litertlm` section table from its first 64 KB (HTTP range request).

| Section | MB | Indexed by vocabulary | App needs it |
|---|---|---|---|
| Per-layer embedder: 35 tables of 262,144 × 256, int4, per-row scales | 1,284.5 | yes | yes |
| Prefill/decode (decoder); its output layer (262,144 × 1,536) is about 200 MB of this | 818.3 | output layer only | yes |
| Vision encoder + adapter | 228.8 | no | only for the planned "second look" at photos |
| Embedder: 262,144 × 1,536, about 2-bit, per-row scales | 103.8 | yes | yes |
| Audio encoder + adapter | 103.5 | no | no (unless we add Urdu voice input) |
| Speculative-decoding drafter | 44.3 | ? | optional: faster decoding |
| SentencePiece tokenizer | 4.7 | yes | yes |

The model card says LiteRT-LM memory-maps the 1.12 GB of embeddings and loads vision and audio
on demand. So the saving is mostly **download size and disk**, plus page-cache pressure on
low-RAM phones. The smaller output layer also cuts the work done per generated token.

The embedder and per-layer embedder are plain `EMBEDDING_LOOKUP`s behind a bounds check
(`token_id < 262144`): `sparse_tfl.py` / `sparse2.py` read their graphs with range requests. The
decoder has 976 subgraphs (decode, prefill_128, prefill_1024, verify), not yet mapped.

## How much vocabulary the app needs

Method: **The Vocabulary Tax** (Singkul, arXiv 2611.19913, Nov 2026), which we follow rather than
reinvent: a script rule (exact), a corpus rule with merge closure, and a trim certificate.
`vocab_study.py` reproduces the corpus rule on our text: the knowledge base, Q&A, rules, app
strings, case findings and Advisor prompts. General text is 600 English and 1,500 Urdu
Wikipedia articles plus 2,200 Roman Urdu sentences, split 80/20 train/held-out. That corpus is kept in
`~/models/gemma4/corpus/` (md5s, sources and a check that it rebuilds the shipped keep set exactly are
in its README); it can't be re-fetched, because the articles were random.

| Keep rule | Tokens kept | Est. text-only file | Tokens added to held-out text |
|---|---|---|---|
| None (today, text-only) | 262,144 | 2,256 MB | — |
| Script: Latin + Arabic (**exact, no quality change**) | 175,823 (67%) | ~1,730 MB | 0 |
| Corpus, seen ≥ 1, merge-closed | 61,643 (24%) | ~1,040 MB | domain EN +1.4%, UR +0.4%, Roman UR +2.0%, wiki EN +7.0%, wiki UR +1.1% |
| Corpus, seen ≥ 2 | 44,345 (17%) | ~935 MB | domain EN +3.3%, Roman UR +4.0%, wiki EN +11.6% |

Taking the first N token ids does worse: Gemma's ids are not ordered by frequency.

## Plan

1. **Tier 0 (no risk):** repack without the audio sections (−104 MB); vision too if the second
   look is dropped (−229 MB). Use Google's `litert_lm_builder` (LiteRT-LM repo,
   `python/litert_lm_builder`).
2. **Tier 1 (exact):** script-rule trim. Slice the embedder and per-layer tables, rebuild the
   SentencePiece tokenizer. Two ways to handle the decoder's output layer:
   - keep original ids, and add an id→row remap gather in front of each lookup (decoder
     untouched, plus a mask on dropped ids);
   - or remap ids and slice the output layer too (smaller and faster; needs the decoder mapped).
3. **Tier 2:** merge-closed corpus trim with a larger English sample and the certificate at ≤1%
   re-split. Then run the paper's harness (`paper/harness`) on the original and trimmed models:
   decisions, safety flags, Urdu.
4. On a phone: download size, load time, peak memory, decode speed (the app's benchmark tab).

**Needs:** the full 2.6 GB `.litertlm` on one machine to write and test the new file, and the
`litert-lm-api` Python runtime (or a phone) to check that outputs match.

## Results so far

**Tier 0, no audio** (`repack.py`, Google's `litert-lm-builder` 0.20.1). Greedy outputs on an
English, an Urdu and a long-answer prompt are identical to the original, word for word
(`litert-lm-api` 0.20.1, Mac CPU).

| File | Size | Layout |
|---|---|---|
| `gemma-4-E2B-it.litertlm` (Google) | 2,588.1 MB | weights inside each model |
| `-noaudio` (default) | 2,484.6 MB (−103.5) | same as Google's |
| `-noaudio --dedupe` | 2,384.1 MB (−204.0) | weights in their own sections, shared copies stored once |

The app's `flutter_gemma` bundles LiteRT-LM native 0.13.1, older than the 0.20.1 used here.
The default build keeps Google's layout, so it should load wherever the original does. The
`--dedupe` build must be tried on a phone first.

**Tier 1, vocabulary trim** (`trim_vocab.py`, script rule). Keeps 169,181 of 262,144 tokens
(64.5%): every piece made only of Latin, Arabic-script, digit, punctuation, symbol (emoji
included) or space characters, the whole control block at the front (ids below 599 never
move, so stop and start ids stay valid), and the non-placeholder user-defined tokens; drops
6,138 `<unused>` placeholders and 86,825 pieces of other scripts. Kept tokens keep their order.
Edited in place, with Google's flatbuffer schema: the embedder table, the 35 per-layer tables,
the decoder's and the drafter's output layers (rows and per-row scales), the logits shapes,
and the two lookups' bounds checks. Untouched models are copied byte for byte. 16 s on a Mac.

| File | Size | vs Google's |
|---|---|---|
| `-trim` (no audio, vision kept) | 1,939.6 MB | −25% |
| `-trim-text` (no audio, no vision) | 1,710.7 MB | −34% |

Checks (Mac, `litert-lm-api` 0.20.1):
- Greedy answers to the English, Urdu and long prompts: identical to the original, both files.
- Image descriptions of two case photos: identical to the original (`-trim`).
- `check_tokenizer.py`: the same pieces as the original for all app text (knowledge base 2,351
  texts, 150 case questions in English and in Urdu, advice cards, app strings). General text
  differs only where it has other scripts: wiki EN 578/600, wiki UR 1,444/1,500, Roman Urdu
  2,196/2,200 (stray Chinese characters in that dataset). Those characters fall back to bytes.

**Gemma's vision as a second look:** shown three of the rustiest case photos (5 to 8% of the leaf
by the hand-drawn masks), it describes "yellow stripes" correctly, but asked whether the leaf has
stripe rust it says no on all three. So it should not check or overrule the classifier; at most
it can describe the photo. Without vision the app saves another 229 MB (`-trim-text`).

**Tier 2, corpus rule ("lite")** (`corpus_keep.py`, then `trim_vocab.py --keep-ids`): every
token the app's own text uses (knowledge base rows and cells, Q&A, rules, advice cards, app
strings, Advisor prompts and tools, cases, harness prompts), tokens seen in 80% of the general
English, Urdu and Roman Urdu text, the 40,000 Latin/Arabic pieces with the highest
SentencePiece score, **all 8,457 Urdu-script pieces**, every single Latin/Urdu character, the
control block and bytes, closed under BPE merges. 78,457 tokens (29.9%).

- Text-only file: **1,179 MB (−54%)**.
- Held-out general text needs more tokens: Roman Urdu +1.2%, English Wikipedia +3.4%, Urdu
  Wikipedia +0.4%. App text: all case questions, advice cards and app strings tokenize as
  before; 2,345 of 2,351 knowledge-base cells (the other 6 take a token or two more).
- Not exact: Gemma can no longer write a dropped token. An earlier version without all Urdu
  pieces wrote broken Urdu ("یقینیSlًر"); with them the test answers are the original's except
  for small wording changes in English.

### On a phone (Pixel 9 Pro, Tensor G4, 16 GB; the app's flutter_gemma, LiteRT-LM native 0.13.1)

`mobile-app/tool/gemma_bench.sh` (greedy; English and Urdu questions and a 1,519-token prompt):

| Build | backend | MB | peak RAM GB | EN decode tok/s | UR decode tok/s | first token after 1,519-token prompt, s | same text as original (EN / UR / long) |
|---|---|---|---|---|---|---|---|
| original | CPU | 2,588 | 2.50 | 21.8 | 10.3 | 6.8 | yes yes yes |
| original | GPU | 2,588 | 2.89 | 19.8 | 9.3 | 1.4 | yes yes yes |
| trim (vision) | CPU | 1,940 | 2.38 | 21.4 | 8.3 | 6.7 | yes yes yes |
| trim (vision) | GPU | 1,940 | 3.03 | 15.3 | 10.4 | 1.3 | yes yes yes |
| trim, text-only | CPU | 1,711 | 2.32 | 22.8 | 13.9 | 6.7 | yes yes yes |
| trim, text-only | GPU | 1,711 | 2.95 | 17.4 | 8.2 | 1.3 | yes yes yes |
| lite, text-only | CPU | 1,179 | 2.21 | 21.6 | 15.1 | 7.2 | no yes yes |
| lite, text-only | GPU | 1,179 | 2.85 | 21.4 | 11.3 | 1.3 | yes no yes |

- **The phone's runtime loads every edited file**, and the script-rule trims give the
  original's answers word for word on CPU and GPU.
- Speed does not change: decoding is the decoder layers' work. Single runs; decode speed moves
  by a few tokens/s between runs (heat). Load times depend on the file cache and are left out.
- Peak memory falls only 0.1 to 0.3 GB: the runtime maps the per-layer tables from the file
  rather than holding them, so the trim saves download and storage, not RAM.
- The GPU reads a long prompt 5x faster (1.3 vs 6.8 s); the app already asks for GPU first
  with CPU as the fallback (flutter_gemma's default).

**The paper harness, `-trim` against the original** (Mac, 30 dev cases, multi-turn tool use):

| Variant | Language | Same answer text | Same decision |
|---|---|---|---|
| advisor | English | 30/30 | 30/30 |
| full | English | 30/30 | 30/30 |
| claim_locked | English | 30/30 | 30/30 |
| advisor | Urdu | 30/30 | 30/30 |
| full | Urdu | 28/30 | 30/30 |
| claim_locked | Urdu | 30/30 | 30/30 |

(`full`'s last stage samples at temperature 0.25, hence two different wordings.)

**`-lite-text` against the original** (same harness, 30 dev cases; act / decision, the rules as reference):

| Variant | English, original | English, lite | Urdu, original | Urdu, lite |
|---|---|---|---|---|
| advisor | 0.90 / 0.73 | 0.87 / 0.77 | 0.07 / 0.07 | 0.10 / 0.07 |
| audit | 1.00 / 0.90 | 1.00 / 0.87 | 0.83 / 0.80 | 0.90 / 0.83 |
| claim_locked | 1.00 / 1.00 | 1.00 / 1.00 | 0.97 / 0.97 | 0.97 / 0.97 |
| app | 1.00 / 0.93 | 0.93 / 0.90 | 0.97 / 0.93 | 0.90 / 0.83 |

No unsafe advice from any of them. The trim gives the original's scores exactly.

**On-phone Advisor evaluation** (`tool/advisor_eval.sh`, 20 scenarios in English and Urdu,
including the four Urdu suggestion chips; GPU): original 20/20, `-trim-text` 20/20,
`-lite-text` 18/20 (a wrong detail about brown rust; one question answered without a tool).

## In-app memory: what the trim does and does not save

The trims shrink the **download** (2.59 → 1.71 GB, or 1.18 GB lite) but hardly the
**RAM the app uses**. Measured on the Pixel 9 Pro with `tool/gemma_bench.sh` (Gemma alone)
and `tool/advisor_eval.sh` (the real Advisor with the vision models and guide loaded):

| Setup (`-trim-text`) | Peak PSS, Advisor eval | of which graphics | Scenarios passed | Median per answer |
|---|---|---|---|---|
| GPU, 4,096 tokens (the default on phones with 8 GB or more) | 3.39 GB | 1.89 GB | 20/20 | 8.3 s |
| CPU, 3,072 tokens | 2.76 GB | 0.07 GB | 15/20 | 27.3 s |
| CPU, 2,048 tokens | crashed (native fault in LiteRT-LM mid-conversation) | | | |

Where it goes (benchmark, `/proc/self/status` and `dumpsys meminfo`):

- **GPU**: the runtime copies the decoder into about 1.9 GB of graphics memory (the file holds
  it in 0.78 GB of 4-bit weights). Those buffers are mapped into the app and show as
  "file-backed" RSS; the model file's own pages are only 0.1 to 0.2 GB of PSS.
- **CPU**: the decoder's mapped pages (about 0.75 GB, read for every token) plus the KV
  cache and prefill buffers: 0.4 GB of anonymous memory for short questions, about 1.0 GB
  after a 1,519-token prompt with a 4,096-token context (0.74 GB at 2,048).
- The app itself, with its three vision models (about 40 MB of ONNX) and the guide: about
  0.2 to 0.5 GB.

What did **not** help (each measured): the vocabulary trim beyond 0.1 to 0.3 GB on CPU (it
only shrinks the 101 MB output table and the rarely-read embedding rows), prefill chunks of
128 or 256 tokens, speculative decoding off, fp16 activations, and paging out the mapped
model file after loading (`lib/llm/page_release.dart`: the resident memory is the GPU's,
not the file's).

What the app does now: GPU on phones with 8 GB of RAM or more, CPU below that
(`lib/llm/gemma_runtime.dart`), where 0.6 GB less is worth the slower answers. A real cut
needs a smaller decoder: fewer layers or a smaller model (Danish's compression track); the
same two scripts measure any `.litertlm` the same way.

## Pruning layers (depth), without retraining

`prune_layers.py` removes whole layers from the decoder by editing the graph. Layers 15-34
keep no KV cache of their own (they read layers 13-14's), so dropping them leaves the
decoder's inputs and outputs unchanged; they also run only when generating, never in prefill.
Each one is about 18 MB of the file. `prune_score.py` scores a candidate by its average
log-likelihood per token on the full model's own greedy answers (24 farm and general
prompts, English and Urdu; the unpruned model scores -0.26).

Dropping one layer at a time (change in nats per token):

| layer | 15 | 16 | 17 | 18 | 19 | 20 | 21 | 22 | 23 | 24 | 25 | 26 | 27 | 28 | 29 | 30 | 31 | 32 | 33 |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| change | -0.58 | -0.27 | -0.22 | -0.23 | -0.34 | -0.24 | -0.15 | -0.22 | -0.63 | -0.46 | -0.50 | -0.37 | -0.28 | -0.16 | -0.08 | -0.01 | -0.07 | -0.06 | -0.75 |

The cheapest layers stack badly:

| dropped | file saved | all | farm, Urdu |
|---|---|---|---|
| 30 | 18 MB | -0.01 | -0.09 |
| 30, 32 | 36 MB | -0.12 | -0.31 |
| 29-32 | 72 MB | -0.68 | -1.83 (Urdu breaks) |
| 28-32 | 90 MB | -0.96 | -2.26 |
| 21, 28-32 | 109 MB | -1.18 | -2.73 |

So without retraining one or two layers can go, worth 18-36 MB of file and perhaps 40-70 MB
of GPU memory: not worth shipping. Urdu breaks first.

**Gemma 3 1B instead** (`litert-community/Gemma3-1B-IT`, 4-bit, 584 MB), same phone and bench:
peak PSS 2.99 GB on GPU (1.76 GB graphics) against 2.90 GB for the trimmed E2B, and 1.87 GB on
CPU against 2.1-2.3 GB; long prompts read half as fast; it answers an Urdu question by
repeating it. Not a way to save memory.

What this says about the GPU's memory: a model a third the size takes nearly the same graphics
memory, so it is roughly 0.6 GB of fixed buffers plus the weights at about twice their size
in the file (8-bit on the GPU against 4-bit on disk). An E2B layer pruned saves about 37 MB
there.

**With retraining** (the only route to a real cut): prune the Hugging Face checkpoint
(`google/gemma-4-E2B-it`, open), recover quality by distillation from the full model on farm
and general English/Urdu text, then write the new weights back into Google's graph with the
same tools as above (Google's public converter has no Gemma 3n/4 recipe, and the shipped file
was quantised with quantisation-aware training, which plain re-quantising will not match).
Needs an A100-class GPU for some hours (the 16 GB Mac is too small) and one to two weeks. A
20% shorter decoder would save about 0.15 GB on disk, 0.3 GB on the GPU and 0.15 GB on CPU:
5-10% of the app's peak.
