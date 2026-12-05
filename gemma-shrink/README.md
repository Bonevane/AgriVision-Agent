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
Wikipedia articles plus 2,200 Roman Urdu sentences, split 80/20 train/held-out.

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

Still to measure on a phone: load time, peak memory, decode speed.
