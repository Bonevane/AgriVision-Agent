# Merged paper plan (10 Dec 2026)

*Proposal, not yet agreed with Dr Momina, Zain or Danish. Combines [TRACK_2027.md](TRACK_2027.md)
(Urdu tool-use failure) with track A2 of [Zain's review](lit/zain_research_tracks_2026-12-08.md)
("Lock first, then shrink"). Where they differ, this file is the current plan.*

## Recommendation

One paper, aimed at EMNLP 2027 through ARR. Fallback: an ADRE-style paper at ICDAR 2027, only if an
agronomist is found by about mid-January.

**Claim to test:** small phone models stop acting when asked in Urdu, and English tool use also breaks
as they are shrunk. Moving the decision into a rule engine recovers much of it; we measure the cost on a phone.
Our track supplies the failure, Zain's A2 the fix.

## Evidence so far

15 cases ("clean15", `harness/runs/*-clean15`); spray / don't-spray decision against our rules, automatic scorer.
"Model calls tools" = `advisor` variant; "app controls" = `app` variant.

| Model | EN, model calls tools | EN, app controls | UR, model calls tools | UR, app controls |
|---|---|---|---|---|
| Original Gemma 4 E2B | 15 | 15 | 1 | 15 |
| lt-nov128 (shipped) | 12 | 14 | 1 | 12 (14 by hand) |
| lt-nov128-h29-32a (4 layers cut) | 8 | 14 | 1 | 11 (13 by hand) |

Limits: n = 15, only 3 of them "spray"; `app` also pivots Urdu through English, so locking is not isolated.
Hand readings: `gemma-shrink/EXPERIMENTS_2026-12-06.md`, section 6i.

## Zain's tracks: verdicts

| Track | Verdict | Why |
|---|---|---|
| A2 Lock first, then shrink | Merge | No prior work found combining all parts (quick search; neighbours read as abstracts only) |
| B1, B3 field photos | Start asking now | Rust season is Feb-Mar 2027; missing it costs a year |
| A1 Pixels to sprays | Not yet | Rust pixels are at most 3.0% of any of the 100 NWRD photos (whole photo, not leaf only) against 2/5/10%-of-leaf cut-offs; only 15 photos unseen by the model |
| B2 Spoken Urdu | Later | Separate data collection |
| A3, A4, B4 | Not assessed here | |
| Danish's Line 1 | Drop | Largely taken: arXiv 2611.26339, 2610.28937 (abstracts checked) |

## Lessons from ADRE (ICDAR 2026)

- 500 EEG recordings with physician reports; we have 150 part-synthetic cases and no expert answers.
- Claims fewer unsupported statements, but its tables report only text similarity (BERTScore gain
  0.3-4.6%). Scoring wrong decisions directly is our improvement.

## Fix before running anything

1. **Rebalance cases.** "Spray" is 1 of 30 dev and 19 of 120 test; always "don't spray" scores 29/30 on dev.
2. **Change A2's main metric.** Unsafe advice is already near zero. Use correct decisions, missed sprays, template-fallback rate.
3. **"Locking is obvious."** It falls back to a correct template, so add a second task beyond farming.
4. **Fix the Urdu scorer.** D004: the template's correct "spray" is scored wrong (probably the later "not the whole field"),
   and "آپ کو سپرے کرنا چاہیے" was rejected as unclear.
5. **Fresh test set.** Clean15 includes 12 test cases, used to compare models; the layer-cut heal's training
   data (`agent_data.py`) comes from the other cases.
6. **Read the possible rival.** "Teaching Small Models When Not to Call Functions" (Vietnamese, Thai),
   doi 10.1145/3805712.3809979. Not read: ACM blocks automated access.
7. Separate locking from the English pivot in the variants.

## Pilot and go/no-go

Four more small models, English and Urdu (~10 GB download, awaiting Rafay's OK).
**Go** if at least two other families score 20+ points lower in Urdu; otherwise a smaller Gemma case study.
Main run: about 30,000 generations to start, not A2's ~500,000.

## Needs

| Need | Who | By |
|---|---|---|
| Agree on one merged paper | Dr Momina, all | week of 10 Dec |
| Ask NARC and AARI for field access | Dr Momina | week of 10 Dec |
| OK the pilot download | Rafay | now |
| Scorer and case fixes | Rafay | 20 Dec |
| Pilot | Rafay | early Jan |
| Roman Urdu questions, second native checker | Zain | Jan |
| Compressed models, cluster time | Danish | Jan-Feb |
| Agronomist (required for ICDAR) | Dr Momina | mid-Jan |

## Deadlines (checked 10 Dec 2026)

- ACL 2027: ARR 4 Jan (official). Too soon.
- ICDAR 2027: abstract 26 Feb, paper 5 Mar ([official call](https://icdar2027.org/call-for-papers)).
- EMNLP 2027: not announced; late May is an estimate ([ARR dates](https://aclrollingreview.org/dates)).
