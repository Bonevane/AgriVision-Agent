"""
Builds rag_v4 — the curated wheat stripe/yellow rust RAG corpus — from the
reviewed candidates in Dataset/rag_staging/rag_v4_candidates_STAGING.xlsx.

Every row below carries the staging `candidate_id` it came from, so the audit
trail back to the staging sheet stays intact. Rejected candidates are recorded
in decisions.csv with the reason, not silently dropped.

Curation rules applied (see README.md for the rationale):
  1. No unsourced numbers. Every $/ha figure, efficacy percentage and yield
     figure that the staging sheet marked "illustrative" is gone.
  2. Nothing that the staging sheet's own verification contradicted survives as
     written -- it is either corrected to what the source actually says, or cut.
  3. Fungicide rows keep chemistry, FRAC group, timing and PHI. Application
     rates only appear where a real trial/advisory is cited (Pakistan, India).
  4. Variety rows only assert resistance genes that verification confirmed.
     Varieties documented as susceptible are kept AS susceptible -- that is
     useful, correct information, and the inverse of what v1/v2 claimed.
  5. Stripe/yellow rust (Puccinia striiformis) is the scope. Leaf and stem rust
     appear only for differential diagnosis, never as treatment advice.
"""

import csv
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))

FIELDS = ["id", "category", "candidate_id", "topic", "content", "source_name",
          "source_url", "confidence", "region_scope", "transfers_to_pakistan"]

# The deployment target is PAKISTAN. Much of the best-sourced material is Indian Punjab
# (PAU, CIB&RC): the same agro-ecological zone, but a different regulator and a different
# set of released varieties. This field says, per row, whether it can be served as-is.
#   YES              - region-neutral, or Pakistan-native
#   YES_WITH_CAVEATS - Indian Punjab agronomy/practice; same zone, verify locally
#   INDICATIVE_ONLY  - real data, wrong jurisdiction (registered PHI, US label rates)
#   NO               - must not be served to Pakistan (other country's varieties)
TRANSFER_OVERRIDE = {
    230: "NO", 231: "NO", 232: "NO", 233: "NO", 234: "NO", 235: "YES_WITH_CAVEATS",
    246: "NO", 265: "NO", 266: "NO",
    250: "INDICATIVE_ONLY", 251: "INDICATIVE_ONLY", 252: "INDICATIVE_ONLY",
    253: "INDICATIVE_ONLY",
    48: "YES_WITH_CAVEATS", 211: "YES_WITH_CAVEATS", 260: "YES_WITH_CAVEATS",
    240: "YES_WITH_CAVEATS",
}


def _transfers(cand, scope):
    if cand in TRANSFER_OVERRIDE:
        return TRANSFER_OVERRIDE[cand]
    v = scope.lower()
    if "pakistan" in v:
        return "YES"
    if ("global" in v or "standard method" in v or "cross-regional" in v
            or "guardrail" in v):
        return "YES"
    if ("united states" in v or "pacific northwest" in v or "great plains" in v
            or "canada" in v or "spain" in v or "argentina" in v or "ethiopia" in v
            or "kenya" in v or "mexico" in v or "china" in v):
        return "INDICATIVE_ONLY"
    return "YES_WITH_CAVEATS"

CPN = ("Crop Protection Network — An Overview of Stripe Rust of Wheat",
       "https://cropprotectionnetwork.org/publications/an-overview-of-stripe-rust-of-wheat")
WSU_SR = ("Washington State University — Stripe Rust",
          "https://smallgrains.wsu.edu/disease-resources/foliar-fungal-diseases/stripe-rust/")
WSU_26 = ("Washington State University — 2026 stripe rust forecast",
          "https://smallgrains.wsu.edu/26rust1/")
PLANTS26 = ("Plants (MDPI) 2026 review of wheat stripe rust",
            "https://pmc.ncbi.nlm.nih.gov/articles/PMC13074340/")
CHEN14 = ("Chen & Kang 2014, Molecular Plant Pathology (PMID 24373199)",
          "https://bsppjournals.onlinelibrary.wiley.com/doi/10.1111/mpp.12116")
FRAC = ("FRAC — Mode of Action classification",
        "https://www.frac.info/fungicide-resistance-management/by-frac-mode-of-action-group/")
CIMMYT_RUST = ("CIMMYT — Tackling wheat rust diseases requires $108 million a year",
               "https://www.cimmyt.org/news/tackling-wheat-rust-diseases-requires-108-million-a-year-study-shows/")
CIMMYT_ETH = ("CIMMYT — Resistant wheats and Ethiopian farmers battle deadly fungus",
              "https://www.cimmyt.org/news/resistant-wheats-and-ethiopian-farmers-battle-deadly-fungus/")
PK_ENDO = ("Scientific Reports — Control of stripe rust of wheat using indigenous endophytic bacteria",
           "https://pmc.ncbi.nlm.nih.gov/articles/PMC8280153/")
PK_OVERVIEW = ("Ali et al. — An overview of stripe rust of wheat in Pakistan",
               "https://www.researchgate.net/publication/263101425_An_overview_of_stripe_rust_of_wheat_Puccinia_striiformis_f_sp_tritici_in_Pakistan")
ALBERTA = ("Alberta Grains — Foliar Fungicide Q&A",
           "https://www.albertagrains.com/the-growing-point/articles-library/foliar-fungicide-q-a")
THRESH = ("El Jarroudi et al. 2017, Plant Disease 101(5):693-703 — A Threshold-Based Weather Model for "
          "Predicting Stripe Rust Infection in Winter Wheat",
          "https://apsjournals.apsnet.org/doi/10.1094/PDIS-12-16-1766-RE")
KSU_EP130 = ("Kansas State University Extension EP130 — Foliar Fungicide Efficacy Ratings for Wheat Disease Management",
             "https://www.plantpath.k-state.edu/extension/wheat-and-forages/documents/Fungicide-Efficacy-Ratings-for-Wheat-EP130.pdf")
COBB = ("Chaudhari et al. 2024, Plant Archives 24(2):863-868 — Assessment of stem rust severity of "
        "different wheat varieties (Table 1, modified Cobb's scale of Peterson et al. 1948)",
        "https://www.plantarchives.org/article/121-Assessment%20of%20stem%20rust%20severity%20of%20different%20wheat%20varieties.pdf")
PJB_GENES = ("Qamar et al. 2014, Pak. J. Bot. 46(2):613-617 — Determination of Rust Resistance Genes in "
             "Pakistani Bread Wheats",
             "https://www.pakbs.org/pjbot/PDFs/46(2)/31.pdf")
PSTLINEAGE = ("Review of Puccinia striiformis race lineages (PMC10748773)",
              "https://pmc.ncbi.nlm.nih.gov/articles/PMC10748773/")
# Rows still carrying this marker have NOT been verified first-hand against a fetched
# source. They are standard textbook/label-level statements, but that is an assertion of
# my own, not a citation. They are flagged in decisions.csv as PENDING-SOURCE and should
# not be treated as being on the same footing as the fetched-and-quoted rows.
GENERAL = ("UNSOURCED — standard plant-pathology/label knowledge, not yet verified "
           "against a fetched primary source", "")

# ---------------------------------------------------------------------------
# category -> rows. Each row: (candidate_id, topic, content, source, confidence, scope)
# ---------------------------------------------------------------------------

CORPUS = {}

CORPUS["disease_biology"] = [
    (128, "Causal organism",
     "Wheat stripe rust, also called yellow rust, is caused by Puccinia striiformis f. sp. tritici (Pst), an "
     "obligate biotrophic fungus that belongs to the family Pucciniaceae. Being an obligate biotroph, it needs a "
     "living wheat plant to survive. This is why management targets the living crop, the green bridge between crops, "
     "and the plant's own resistance, rather than anything that could be done to the soil.",
     PLANTS26,
     "High (fetched first-hand). The staging sheet cited a paywalled CABI page for this; the same facts are stated "
     "directly in an accessible source. The additional v3 claim that it 'cannot be cultured on artificial media' is "
     "NOT in this source and has been dropped.", "Global"),
    (129, "Life cycle and alternate host",
     "Puccinia striiformis is now classified as a heteroecious macrocyclic rust pathogen, meaning it needs two "
     "different host species to complete its full sexual cycle. Berberis (barberry) species including B. chinensis, "
     "B. holstii, B. koreana and B. vulgaris were identified as alternate hosts supporting the pycniospore and "
     "aeciospore stages, and Oregon grape (Mahonia aquifolium) is also a host for the sexual phase. In practice, "
     "urediniospores maintain the dominant asexual stage of the pathogen population on the primary host (wheat), and "
     "it is this asexual phase that is responsible for wide-scale stripe rust epidemics. Removing barberry therefore "
     "does not by itself stop an epidemic.",
     CHEN14, "High (fetched from the PDF you supplied; text extracted locally). The specific Berberis and Mahonia "
     "species are new detail the staging sheet did not carry.", "Global"),
    (130, "Spore dispersal distances",
     "Urediniospores can survive long enough to be transported hundreds to thousands of kilometres in upper air "
     "currents. Documented dispersal distances for Pst urediniospores include 500 km, 800-1200 km, and up to "
     "1700-2400 km across continents. This is why a region with no local rust in autumn can still face an epidemic "
     "from inoculum blown in from elsewhere, and why regional surveillance matters as much as field scouting.",
     PLANTS26,
     "High (fetched first-hand). Replaces the staging sheet's vague 'thousands of km' paraphrase, cited to a "
     "paywalled CABI page, with the actual documented distance figures.", "Global"),
    (131, "Temperature range for infection and development",
     "Optimal conditions for disease include temperatures between 50-64 F (10-18 C) and intermittent rain or dew "
     "events. Stripe rust can develop on wheat at lower temperatures than other rusts: optimum urediniospore "
     "germination occurs at 44-59 F (7-15 C), and infection and disease development is most rapid between 50-60 F "
     "(10-16 C). Note that two reputable extension sources give slightly different upper bounds for the development "
     "optimum (64 F and 60 F); treat the low-to-mid teens Celsius as the risk zone rather than a precise cutoff.",
     CPN, "High (both ranges fetched verbatim: 50-64 F from Crop Protection Network, 44-59 F germination and "
     "50-60 F development from UGA Extension C960. The germination range was dismissed as 'drift' in staging but is "
     "real -- it was simply credited to the wrong source.)", "Global"),
    (132, "Infection cycle speed",
     "Once infection occurs, the fungus may produce new generations of urediniospores in as few as 10 days under "
     "optimal environmental conditions. This short cycle is why stripe rust can go from a few pustules to a field-wide "
     "epidemic within a few weeks, and why scouting intervals longer than about a week can miss the window.",
     CPN, "High (verbatim quote confirmed)", "Global"),
    (133, "Where new-season inoculum comes from",
     "In the United States, most of the inoculum for wheat produced in the Northern Great Plains, Midwest, and Ontario "
     "regions originates from long-distance spore movement from southern states rather than from local overwintering. "
     "The general principle -- that a season's first infections often arrive from a warmer source region rather than "
     "from the field itself -- is broadly applicable, but the specific source regions are US-specific.",
     CPN, "High (verbatim; region scope kept explicit)", "United States (principle generalizes)"),
    (60, "Weather conditions that trigger an infection event",
     "A validated threshold-based weather model identifies a stripe rust infection event as relative humidity above "
     "92% with temperature between 4 C and 16 C for a minimum of 4 continuous hours, associated with rainfall of "
     "0.1 mm or less. Heavy rain does not favour infection -- it washes spores off. Prolonged dew is the key moisture "
     "source rather than rainfall.",
     THRESH, "High (verbatim from PubMed abstract; journal page paywalled)", "Global"),
    (173, "Dew period requirement",
     "Temperatures from 10-18 C (50-64 F) with 6 hours of dew are optimal for infection and disease development. "
     "Temperature matters less once infection has occurred, but disease slows at 32 C (90 F) or above and with shorter "
     "dew periods. Irrigation timing that shortens leaf wetness duration therefore reduces infection risk.",
     WSU_SR, "High (full page fetched and confirmed)", "Global"),
]

CORPUS["symptoms_diagnosis"] = [
    (134, "Early symptoms",
     "Stripe rust symptoms first appear as small chlorotic (yellowing) lesions on leaves. Yellow to light orange "
     "pustules (uredia) eventually emerge from these lesions.",
     CPN, "High (verbatim quote confirmed)", "Global"),
    (135, "The characteristic striping pattern",
     "After tillering (Feekes growth stage 5 / Zadoks growth stage 30), pustules develop parallel to the leaf veins, "
     "which gives the foliage a distinct striped appearance. This stripe alignment is the single most reliable visual "
     "cue separating stripe rust from the other wheat rusts.",
     CPN, "High (verbatim quote confirmed)", "Global"),
    (172, "Field identification procedure",
     "The first sign of stripe rust is the appearance of yellow streaks (pre-pustules), followed by small, bright "
     "yellow, elongated uredial pustules arranged in conspicuous rows on the leaves, leaf sheaths, glumes and awns. "
     "Mature pustules break open and release yellow-orange masses of urediniospores. Practical field check: rub your "
     "fingers over the leaf blade and look for yellow powdery residue, and use a hand lens to look for symptoms on all "
     "parts of the plant.",
     ("University of Georgia Cooperative Extension — Wheat Disease Identification",
      "https://fieldreport.caes.uga.edu/publications/C960/"),
     "High (full page fetched; unsupported timeline/teliospore/yield details from the draft removed)", "Global"),
    (136, "Spread to other plant parts in severe infections",
     "In severe infections pustules are not confined to the leaf blade -- they also appear on leaf sheaths, glumes and "
     "awns, further reducing photosynthetic capacity and grain fill.",
     ("University of Georgia Cooperative Extension — Wheat Disease Identification",
      "https://fieldreport.caes.uga.edu/publications/C960/"),
     "High (pustule locations confirmed verbatim by UGA source)", "Global"),
    (137, "Telling stripe rust apart from leaf rust",
     "Stripe rust pustules are yellowish-orange, much smaller than those of leaf rust, and are neatly arranged in "
     "groups forming distinct stripes. Leaf rust produces small, up to 1/16 inch long, round to oval fruiting bodies "
     "with reddish-orange urediospores, either scattered or clustered on the leaves and leaf sheaths, predominantly "
     "on the leaf blade and sheath. Temperatures of 77 to 86 F are ideal for leaf rust development, whereas stripe "
     "rust develops best under much cooler conditions (50 to 64 F). Warm late-season weather therefore favours leaf "
     "rust; cool spring weather favours stripe rust.",
     ("Ohio State University Extension, Ohioline — Rust Diseases of Wheat",
      "https://ohioline.osu.edu/factsheet/plpath-cer-12"),
     "High (fetched first-hand; replaces a placeholder 'general knowledge' attribution with verbatim extension text)", "Global"),
    (138, "Telling stripe rust apart from stem rust",
     "Stem rust pustules are much larger than stripe rust pustules, orange-red, and oval to elongated. They develop "
     "predominantly on the stem, leaf blade and sheath, and occasionally on parts of the spike, and the uredinia tear "
     "the plant tissue, giving the affected stem and leaf a distinctly tattered appearance. Stem rust shares leaf "
     "rust's warmer optimum (around 77 to 86 F), well above stripe rust's 50 to 64 F. If the pustules are large, "
     "orange-red, ragged and on the stem, it is not stripe rust.",
     ("Ohio State University Extension, Ohioline — Rust Diseases of Wheat",
      "https://ohioline.osu.edu/factsheet/plpath-cer-12"),
     "High (fetched first-hand; replaces a placeholder 'general knowledge' attribution with verbatim extension text)", "Global"),
]

CORPUS["epidemiology_races"] = [
    (139, "Aggressive thermotolerant lineages (PstS1, PstS2, Warrior, Kranich)",
     "A major cause of recent losses is the rapid emergence and spread of thermotolerant and virulent lineages such as "
     "PstS1 and PstS2, which have demonstrated remarkable adaptability to warmer environments. The Chinese races "
     "CYR32, CYR33 and CYR34 survived and reproduced at temperatures up to 27 C. The Warrior (PstS7) and Kranich "
     "(PstS8) lineages, which emerged in 2009-2011, spread rapidly across the UK, France, Germany, Denmark and "
     "northern Europe, replacing the old European populations, with a Warrior incursion recorded in Turkey in 2014.",
     PLANTS26, "High (fetched first-hand). Two corrections vs the staging draft: the 27 C figure belongs "
     "specifically to CYR32/CYR33/CYR34, not to 'modern Pst races' generally; and while the paper's prose says PstS1 "
     "and PstS2 were 'first identified in East Africa', its own Table 1 gives PstS1 an East African origin and PstS2 "
     "a Middle East/Central Asia origin. The origin claim is therefore left out of this entry as internally disputed "
     "in the source, and handled in the PstS1-vs-PstS2 entry instead.", "Global"),
    (140, "Spread history of PstS1 versus PstS2",
     "These are two distinct but related lineages and their histories should not be conflated. The PstS1 race group "
     "was found for the first time in Kenya in 1982, then Ethiopia (1986), Rwanda and Burundi (1988) and Tanzania "
     "(1990). It was recorded for the first time in the United States in 2000 and in Australia in 2002, being the "
     "cause of the strongest epiphytotics of yellow rust in these countries, and is now annually detected in East "
     "Africa and, in epidemic years, in the United States and Australia. PstS2 is a result of mutation in PstS1 and, "
     "in contrast to PstS1, has become widespread: it was observed in the Middle East and North Africa in the 1990s, "
     "in West Europe in 2002, in West and Central Asia in 2003, and in Ukraine and Azerbaijan in 2015-2016.",
     PSTLINEAGE,
     "High (fetched first-hand). Corrects the PstS1/PstS2 mix-up in rag_v3_cited, and resolves the apparent "
     "'East African origin' conflict noted on the lineages entry: PstS1 is the East African lineage and PstS2 is "
     "derived from it by mutation.", "Global"),
    (143, "Why single-gene resistance does not last",
     "All-stage resistance genes provide strong early-stage protection from infection; however, due to strong "
     "selection pressure, new pathotypes appear rapidly that overcome these genes, making them often short-lived. In "
     "contrast, adult-plant resistance (APR) genes provide partial but long-lasting resistance. This makes them more "
     "durable and valuable.",
     PLANTS26, "High (verbatim quote confirmed)", "Global"),
    (150, "Resistance ratings are time- and region-dependent",
     "All-stage resistance is usually only effective against only some races of the pathogen and can become "
     "ineffective when races of the pathogen change. A variety can therefore become susceptible over time without its "
     "genetics changing at all -- what changes is the pathogen population. A resistance rating is only valid for a "
     "particular region at a particular time, and old variety recommendations must be checked against current local "
     "race surveys. Documented examples in this corpus: PBW 343 in India and Inqilab-91 in Pakistan, both of which "
     "lost their resistance when virulence against Yr27 spread.",
     WSU_SR,
     "High (the mechanism sentence is quoted verbatim from WSU, fetched first-hand; the worked examples are drawn "
     "from the PBW 343 and Inqilab-91 entries in this corpus, both independently verified)", "Global"),
]

CORPUS["resistant_varieties_genes"] = [
    (145, "All-stage resistance versus adult-plant resistance",
     "There are two types of resistance to stripe rust: all-stage resistance (also called seedling resistance) and "
     "adult-plant resistance (APR). All-stage resistance is present throughout the plant's life, but it is usually "
     "only effective against certain races of the fungus, and can become ineffective when races of the pathogen "
     "change. Conversely, seedlings with APR are susceptible, but become resistant after the jointing growth stage. "
     "Note that APR is not automatically race-non-specific, as rag_v2/v3 claimed.",
     CPN, "High (both definitions fetched verbatim from Crop Protection Network, and independently corroborated "
     "word-for-word by WSU. Caveat: the specific sentence 'APR can be race-specific in some instances' that the "
     "staging sheet quoted did not come back in my own fetch of this page, so the claim is stated here as a negative "
     "-- APR is not automatically race-non-specific -- rather than asserted as a source quote.)", "Global"),
    (173, "High-temperature adult-plant resistance (HTAP)",
     "HTAP is a type of adult-plant resistance that requires warming temperatures and older plants, typically jointing "
     "or later, before it becomes effective. Practical consequence: a crop carrying HTAP can show real stripe rust "
     "symptoms early in the season before its resistance switches on. Early symptoms on an HTAP variety are not "
     "necessarily a reason to spray.",
     WSU_SR, "High (full page fetched and confirmed)", "Global"),
    (147, "Pleiotropic multi-disease APR gene clusters",
     "Three pleiotropic multi-pathogen APR genes -- Lr34/Yr18/Sr57/Pm38/Ltn1, Lr67/Yr46/Sr55/Pm46/Ltn3, and "
     "Lr46/Yr29/Sr58/Pm39/Ltn2 -- confer partial resistance to leaf rust, stripe rust, stem rust and powdery mildew "
     "simultaneously. These are the backbone of durable-resistance breeding: each gives partial protection rather than "
     "immunity, but they have held up across decades and continents.",
     ("Review of APR genes in wheat (PMC9437451)",
      "https://pmc.ncbi.nlm.nih.gov/articles/PMC9437451/"),
     "High (exact verbatim match found in source)", "Global"),
    (148, "CIMMYT line Mucuy",
     "Mucuy displays high levels of resistance to both stripe rust and leaf rust in field evaluations in Mexico and "
     "several other countries. It shows intermediate resistance at the seedling stage in the greenhouse but high "
     "resistance to both rusts at the adult-plant stage in the field. Its seedling stripe rust gene is YrMu "
     "(chromosome 2AS) and its seedling leaf rust gene is Lr16 (2BS), plus adult-plant resistance QTL on chromosomes "
     "1BL, 3AS, 3BS, 3DS and 6BS. Field validation was carried out at CIMMYT's Toluca station in Mexico, at KALRO in "
     "Kenya, and at BISA in Ludhiana, India.",
     ("Frontiers in Plant Science 2022",
      "https://www.frontiersin.org/journals/plant-science/articles/10.3389/fpls.2022.880138/full"),
     "High (verbatim quote confirmed)", "Mexico, Kenya, India"),
    (149, "CIMMYT line Kijil",
     "Kijil, a CIMMYT-derived wheat line with superior agronomic performance, exhibited a high level of resistance to "
     "stripe rust across both Mexican and Chinese field environments. Five QTL for stripe rust resistance were "
     "detected, on chromosomes 1BL, 2BS, 3AS, 3BS and 5DL; the 1BL locus likely corresponds to the known resistance "
     "gene Yr29 and the 3BS locus to the Yr30 region.",
     ("PLOS Genetics pgen.1012039",
      "https://journals.plos.org/plosgenetics/article?id=10.1371%2Fjournal.pgen.1012039"),
     "High (verbatim quote confirmed)", "Mexico, China"),
    (166, "Kenya/CIMMYT line Kasuku (triple rust resistance)",
     "Kasuku, a high-yielding wheat variety from Kenya, was developed and released by CIMMYT in 2016 and by the Kenya "
     "Agricultural and Livestock Research Organization (KALRO) in 2018. It stands out for triple rust resistance -- "
     "leaf rust, stripe rust and stem rust -- across diverse environments in both Mexico and Kenya. A recombinant "
     "inbred line population from Kasuku crossed with the triple-rust-susceptible line Apav#1 identified four major "
     "resistance loci.",
     ("Plants (MDPI) — Genetic Dissection of Triple Rust Resistance in Kasuku (PMC11990868)",
      "https://pmc.ncbi.nlm.nih.gov/articles/PMC11990868/"),
     "High (peer-reviewed source, cross-confirmed)", "Kenya, Mexico"),
    (75, "New resistance source: Pakistani landrace PI 388060",
     "Fifty wheat landraces were evaluated against eight stripe rust races from different areas of Pakistan at the "
     "seedling stage, and the landrace PI 388060 -- originating from Punjab, Pakistan -- was identified as resistant "
     "to all these stripe rust races. Crossing PI 388060 with Avocet and chi-square analysis of glasshouse data gave "
     "a good fit to an expected 3:1 segregation ratio, indicating a single major resistance gene. This is a source of "
     "new resistance for breeding programmes, not a variety a farmer can plant today.",
     ("Khalid et al. 2020, Pak. J. Bot. 52(2) — New source of resistance to stripe rust in wheat landrace PI388060",
      "http://dx.doi.org/10.30848/PJB2020-2(10)"),
     "High (fetched from the PDF you supplied; text extracted locally). Full citation now recovered.", "Pakistan"),
    (121, "Gene pyramiding as a breeding strategy",
     "Single all-stage resistance genes provide strong early-stage protection, but under strong selection pressure "
     "new pathotypes appear rapidly that overcome them, making them often short-lived. Adult-plant resistance genes "
     "instead provide partial but long-lasting resistance, which makes them more durable and valuable. Modern "
     "durable-resistance breeding therefore stacks several loci in one variety: the Kenyan/CIMMYT variety Kasuku, for "
     "example, carries four major loci -- QLrYrSr.cim-1BL (Lr46/Yr29/Sr58), QLrYr.cim-2AS (Yr17/Lr37), "
     "QLrYr.cim-3AL and QLrYrSr.cim-6AL. Genetic resistance costs the farmer nothing extra at the point of use; it is "
     "carried in the seed.",
     PLANTS26,
     "High (durability rationale quoted verbatim from PMC13074340; the Kasuku loci are quoted from PMC11990868, both "
     "fetched first-hand. Replaces an UNSOURCED placeholder.)", "Global"),
    (124, "Adult-plant (durable) resistance strategy",
     "The pleiotropic locus Lr34/Yr18/Sr57/Pm38/Ltn1 confers partial resistance to leaf rust, stripe rust, stem rust "
     "and powdery mildew simultaneously, alongside two comparable clusters, Lr67/Yr46/Sr55/Pm46/Ltn3 and "
     "Lr46/Yr29/Sr58/Pm39/Ltn2. The key word is partial: these give slow-rusting protection rather than immunity, "
     "which is why they have stayed effective for decades where single race-specific genes have not. They are best "
     "deployed in combination with race-specific genes rather than alone.",
     ("Review of APR genes in wheat (PMC9437451)", "https://pmc.ncbi.nlm.nih.gov/articles/PMC9437451/"),
     "High (gene clusters and their multi-pathogen partial resistance quoted verbatim, fetched first-hand. Replaces "
     "an UNSOURCED placeholder.)", "Global"),
]

CORPUS["varieties_regional"] = [
    (73, "Pakistan: BARS-09 for rainfed (barani) Punjab",
     "BARS-09 (line 99FJ03) is a high yielding, rust resistant wheat variety for rainfed areas of Punjab, Pakistan, "
     "developed at the Barani Agricultural Research Station, Fatehjang. It was found resistant to both yellow and "
     "leaf rust during 2005-06 and 2006-07. Crop Disease Research Programme (CDRP) Islamabad data gave it a relative "
     "resistance index (RRI) of 9 and 7.1 for yellow rust and 5 and 9 for leaf rust -- acceptable RRI is 5 and "
     "desirable RRI is 7 and above. Agronomy: it matures in 170-175 days, has high tillering capacity and 41.17 g "
     "1000-grain weight, and performs better at a seed rate of 100 kg per hectare with an NPK dose of 90-60-30 kg "
     "per hectare. It also showed tolerance to drought.",
     ("Sajid-ur-Rahman et al. 2012, J. Agric. Res. 50(2) — BARS-09: a high yielding and rust resistant wheat variety "
      "for rainfed areas of Punjab",
      "https://www.researchgate.net/publication/336818053_BARS-09"),
     "High (fetched from the PDF you supplied; text extracted locally). Note this row carries real agronomy -- seed "
     "rate and fertiliser dose -- which is the kind of actionable content the corpus is otherwise thin on.",
     "Rainfed (barani) Punjab, Pakistan"),
    (100, "Pakistan: measured yellow rust severity on named varieties (NWFP, 2007)",
     "Wheat yield of 37 wheat varieties, along with a susceptible check (Morocco), was studied under yellow rust "
     "pressure across three locations of North West Frontier Province, Pakistan during 2007. Considerable high "
     "disease pressure was observed at all locations, with maximum severity of 100% at Cereal Crop Research "
     "Institute. Excluding the susceptible check, maximum severity among tested varieties was 70% for Faisalabad-85 "
     "at Agricultural University Peshawar, 70% at NIFA for Inqilab-91, Faisalabad-83 and Tandojam-83, and 80% at "
     "CCRI. Bahawalpur-95, Suleman-96, Kohsar-93, Fakhre-Sarhad, Tatara and Frontana had relatively lower severity.",
     ("Ali et al. 2009 — Variability in wheat yield under yellow rust pressure in Pakistan",
      "https://www.researchgate.net/publication/236368144_Variability_in_wheat_yield_under_yellow_rust_pressure_in_Pakistan"),
     "High (fetched from the PDF you supplied; text extracted locally). IMPORTANT: this source does NOT support the "
     "Faisalabad-2008 claim it was attached to -- it covers Faisalabad-83 and Faisalabad-85, and the study ran in "
     "2007, before Faisalabad-2008 existed. That was a variety-name collision; the Faisalabad-2008 claim is rejected "
     "and this row carries what the paper actually measured.",
     "North West Frontier Province, Pakistan"),
    (99, "Pakistan: Inqilab-91 has broken down and is banned in places",
     "Inqilab-91, the mega variety of Pakistan, does not carry Yr18. This variety has become susceptible to stripe "
     "rust due to the breakdown of resistance of the Yr27 gene. Inqilab-91 occupied about 6 million hectares of area "
     "under wheat in Pakistan up to 2007-08, and has been banned for cultivation in some parts of Pakistan. It should "
     "not be planted or recommended for stripe rust resistance.",
     PJB_GENES,
     "High (fetched first-hand; PDF text extracted locally). Corrects both rag_v1/v2's Lr26/Yr9/Sr31 claim and my own "
     "earlier draft's Lr10/Lr27+Lr31 claim -- the source attributes the breakdown specifically to Yr27, the same gene "
     "whose defeat ended PBW 343 in India.", "Pakistan"),
    (71, "Pakistan: cultivars confirmed to carry the durable Lr34/Yr18 locus",
     "Molecular markers were used to investigate the presence of the leaf rust and stripe rust resistance gene "
     "cluster Lr34/Yr18 and the stem rust resistance gene Sr2 in 52 Pakistani bread wheat cultivars/lines. Thirteen "
     "of the studied cultivars/lines carry Lr34/Yr18: 03FJ26, NR 337, NR 339, NR 347, NR 350, Manthar, Margalla 99, "
     "Iqbal 2000, Saleem 2000, Wafaq 2001, Marwat 2001, Pirsabak 2004 and Fareed 2006. These are the Pakistani "
     "varieties with a documented durable adult-plant resistance locus, as distinct from varieties merely listed as "
     "released or recommended.",
     PJB_GENES,
     "High (fetched first-hand; PDF text extracted locally). This REPLACES the staging sheet's PARC 'list of "
     "developed varieties' rows, which named varieties without establishing any resistance status.", "Pakistan"),
    (72, "Pakistan: low frequency of durable resistance is the underlying problem",
     "Stem rust resistance gene Sr2 was observed in 36 Pakistani spring wheat cultivars/lines. However, a low "
     "frequency of Lr34/Yr18 was found in Pakistani wheats -- only 13 of 52 cultivars tested -- and this gene cluster "
     "needs to be incorporated into Pakistani wheats for durable rust resistance. The slow rusting gene Sr2 needs to "
     "be combined with additional stem rust resistance genes to establish durable resistance in modern cultivars.",
     PJB_GENES, "High (fetched first-hand; PDF text extracted locally)", "Pakistan"),
    (101, "India: PBW 343",
     "PBW 343, an Attila sib (ND/VG9144//KAL/BB/3/YACO/4/VEE#5), was developed at CIMMYT, Mexico, and released for "
     "general cultivation under timely sown irrigated conditions in the entire North West Plains Zone, including "
     "Punjab, in 1995. It carries the 1B/1R wheat-rye translocation, which enhances adaptability. By 2002-2003 it "
     "occupied more than 90% of the wheat-growing area in Punjab and about 7 million hectares across the NWPZ. Its "
     "stripe rust resistance came from gene Yr27, derived from Selkirk, and by virtue of Yr27 it withstood the spread "
     "of Yr9 virulence. After an unbroken reign of about 10 years, virulence against Yr27 made PBW343 susceptible to "
     "stripe rust.",
     ("Variety and gene record (PMC7905314)",
      "https://pmc.ncbi.nlm.nih.gov/articles/PMC7905314/"),
     "High (fetched first-hand). MAJOR CORRECTION: the staging sheet marked this row 'VERIFIED -- full match' for "
     "Punjab Agricultural University, 1995, and Lr26/Yr9/Sr31. The source says PBW343 was developed at CIMMYT, that "
     "its stripe rust gene is Yr27 from Selkirk, and that it WITHSTOOD Yr9 virulence before falling to Yr27 "
     "virulence -- the opposite of the 'broke down to Yr9' story in rag_v3_cited and in my own earlier draft.",
     "India, Pakistan"),
    (102, "India: HD 2967 is susceptible to stripe rust",
     "ICAR-HD2967, developed at the Indian Agricultural Research Institute in New Delhi, is a mega variety released "
     "for general cultivation in India's North Western Plain Zone under timely sown irrigated conditions in 2011. It "
     "soon became popular and occupied more than 10 million hectares, and due to its adaptability and high yield was "
     "also recommended for the North Eastern Plain Zone. When screened against stripe rust pathotype 110S119 at the "
     "adult plant stage (rust response 60S), HD2967 was susceptible to stripe rust; it also showed leaf rust "
     "susceptibility at the seedling stage against pathotype 77-5.",
     ("Plants (MDPI) 11(9):1152 — Marker-Assisted Improvement of Bread Wheat Variety HD2967",
      "https://www.mdpi.com/2223-7747/11/9/1152"),
     "High (fetched from the PDF you supplied; text extracted locally)", "India"),
    (102, "India: named replacements for susceptible PBW 343 and PBW 550",
     "Marker-assisted backcross breeding provides a precise method to transfer rust resistance genes into an "
     "agronomically well-adapted cultivar that has become susceptible due to the evolution of new virulent "
     "pathotypes. Two wheat varieties, Unnat PBW343 and Unnat PBW550, were developed this way and released for "
     "cultivation in 2017 to replace the popular but susceptible Indian wheat varieties PBW343 and PBW550 "
     "respectively, and are giving higher returns to farmers. A farmer still growing PBW 343 has a named, "
     "like-for-like replacement.",
     ("Plants (MDPI) 11(9):1152 — Marker-Assisted Improvement of Bread Wheat Variety HD2967",
      "https://www.mdpi.com/2223-7747/11/9/1152"),
     "High (fetched from the PDF you supplied; text extracted locally). Directly actionable and absent from every "
     "earlier version of this dataset.", "India"),
    (169, "India: DBW 187 (Karan Vandana)",
     "DBW 187, named Karan Vandana, was developed by ICAR and the Indian Institute of Wheat & Barley Research, "
     "Karnal. It suits the North Western Plains Zone under timely sown, irrigated conditions, and resists yellow "
     "rust, stem rust and brown rust. Reported characteristics: medium duration of 142-145 days, average height "
     "100 cm, yield potential 64.70 quintals per hectare, and high grain iron content at 43.1 ppm.",
     ("Krishi Jagran, citing ICAR-IIWBR release data",
      "https://krishijagran.com/agripedia/dbw-187-karan-vandana-a-high-yielding-disease-resistant-wheat-variety-for-maximum-production-and-healthier-consumption/"),
     "Medium (fetched first-hand, and every figure above is verbatim). Agricultural news citing ICAR data, not a "
     "peer-reviewed source or an official release notification, and its duration figures are internally "
     "inconsistent (it also states maturity at 120 days after sowing). Treat the yellow rust rating as a starting "
     "point to confirm against a current ICAR-IIWBR variety notification before advising a farmer on it.",
     "North Western Plains Zone, India"),
    # --- East Africa ---
    (167, "Ethiopia: Kakaba and Danda'a released after the 2010 epidemic",
     "After a severe stripe rust epidemic in Ethiopia, two CIMMYT lines were released as resistant replacements: "
     "Picaflor#1, released in Ethiopia as Kakaba, and Danphe#1, released as Danda'a. Almost 500 hectares went under "
     "seed multiplication over the following winter (421 ha of Picaflor#1 and 70 ha of Danphe#1), and in 2010 they "
     "were grown by 900 farmers on small on-farm demonstration plots, with financial support from the USAID Famine "
     "Fund. Two further resistant lines from ICARDA were released in Ethiopia in 2011.",
     CIMMYT_ETH, "High (full article fetched and confirmed)", "Ethiopia"),
    # --- CIMMYT international germplasm (corrected legacy rows) ---
    (95, "CIMMYT: Pavon 76 carries the Lr46/Yr29 slow-rusting locus",
     "In QTL mapping of Pavon 76, SSR marker barc80 mapped to the 1B linkage group; barc80 was earlier reported to be "
     "linked to the adult plant resistance gene Lr46 located on chromosome 1BL. Lr46/Yr29/Pm39 is a pleiotropic gene "
     "which confers slow rusting resistance to leaf rust and stripe rust, and also shows the expression of leaf tip "
     "necrosis. Pavon 76 is therefore a documented carrier of the Lr46/Yr29 durable adult-plant resistance locus.",
     ("Njau et al. 2012, Euphytica — Identification of QTL associated with durable adult plant resistance to stem "
      "rust race Ug99 in wheat cultivar Pavon 76",
      "https://link.springer.com/article/10.1007/s10681-012-0763-4"),
     "Medium-High (fetched from the PDF you supplied; text extracted locally). Scope caveat: this paper is a STEM "
     "RUST (Ug99) study and contains no stripe rust trial data at all. It supports Pavon 76 carrying Lr46, and "
     "states that the Lr46/Yr29 locus confers slow-rusting stripe rust resistance -- but Pavon 76's stripe rust "
     "reaction was not measured here. rag_v1/v2's Lr37/Yr17/Sr38 attribution (Attila's gene set) remains rejected.",
     "Global / CIMMYT germplasm"),
    (97, "CIMMYT: Borlaug100",
     "Borlaug100 is a CIMMYT spring wheat named for the centenary of Norman Borlaug's birth. Its adult-plant "
     "resistance was mapped in a 198-line recombinant inbred population from a cross with Apav#1. Lr46/Yr29 reduced "
     "average leaf rust and stripe rust severities by 13% and 16% respectively in that population, and Yr30 on "
     "chromosome 3BS -- closely linked or pleiotropic to the stem rust gene Sr2 and linked to leaf rust gene Lr27 -- "
     "reduced mean stripe rust severity by 7.2% and leaf rust by 17.2%. These are partial, slow-rusting effects that "
     "add up in combination rather than conferring immunity.",
     ("Genetic dissection of rust resistance in Borlaug100, The Crop Journal",
      "https://www.sciencedirect.com/science/article/pii/S2214514121001604"),
     "High (fetched from the PDF you supplied; text extracted locally). The per-gene severity reductions are new "
     "detail; the Yr17 claim in my earlier draft is not carried because it was not confirmed in this text.",
     "Global / CIMMYT germplasm"),
    # --- North American / Canadian material with confirmed genes ---
    (79, "North America: Jagger carries 2NS with Lr37",
     "Winter wheat cultivar Jagger was found to have an alien chromosomal segment, 2NS, that carries Lr37, a gene "
     "conferring resistance against leaf rust caused by Puccinia triticina. The 2NS/2AS translocation from Aegilops "
     "ventricosa carries Lr37, Yr17 and Sr38 as a linked block, so a variety confirmed to have 2NS carries the stripe "
     "rust gene Yr17 with it -- but note that this particular study mapped and characterised seedling LEAF rust "
     "resistance, and did not itself test Jagger's stripe rust reaction.",
     ("Mapping of seedling leaf rust resistance in winter wheat cultivar Jagger",
      "https://pmc.ncbi.nlm.nih.gov/articles/PMC5982832/"),
     "High for the 2NS/Lr37 finding (fetched from the PDF you supplied; text extracted locally). The Yr17 inference "
     "follows from the known 2NS linkage block rather than from a stripe rust test in this paper, and the row says "
     "so rather than implying Jagger was screened against stripe rust.",
     "United States (Great Plains)"),
    (81, "North America: Duster has only intermediate stripe rust resistance",
     "Duster is a winter wheat from Oklahoma State University, selected from material donated in 1991 with "
     "single-plant selections made in 1995 and released from the advanced line OK93P656H32992C04. Duster is "
     "resistant to current strains of leaf rust, powdery mildew, wheat soilborne mosaic virus and wheat spindle "
     "streak mosaic virus, and shows resistance to the Great Plains biotype of Hessian fly. However, Duster shows "
     "only INTERMEDIATE resistance to stripe rust, along with barley yellow dwarf virus, and moderate susceptibility "
     "to tan spot and septoria, so it should be monitored in continuous no-till wheat systems.",
     ("Oklahoma State University Extension — Duster",
      "https://extension.okstate.edu/programs/wheat-research-and-extension/varieties-characteristics/duster.html"),
     "High (read from the OSU page you saved into Content/). Corrects both rag_v1/v2's Lr1/Lr10/Yr5/Sr24 claim and "
     "my own earlier draft's Lr34/Yr18 claim -- the OSU page names no resistance genes at all, and rates stripe rust "
     "resistance as intermediate rather than resistant.",
     "United States (southern Great Plains)"),
    (80, "North America: TAM 112 is susceptible to stripe rust",
     "TAM 112 (Reg. No. CV-1101, PI 643143), a hard red winter wheat, was developed and released by Texas A&M "
     "AgriLife Research in 2005. Based on natural field infection across 2007-2011, TAM 112 is susceptible to stripe "
     "rust and leaf rust; it was susceptible to stripe rust at the time of release in 2005 and has stayed the same "
     "since then. It carries the leaf rust resistance gene Lr41, inherited from the Aegilops tauschii line TA2460, "
     "but that gene was effective only until 2003 -- from 2004 leaf rust races virulent to Lr41 became dominant "
     "across Texas, and TAM 112 has since scored as high as 100S for leaf rust. It also carries greenbug resistance "
     "genes Gb2 (from Amigo) and Gb3 (from Largo), is highly resistant to powdery mildew, tolerant to Wheat streak "
     "mosaic virus and moderately resistant to Barley yellow dwarf virus, but susceptible to Wheat soilborne mosaic "
     "virus and to the Great Plains biotype of Hessian fly.",
     ("Rudd et al., Journal of Plant Registrations — Registration of TAM 112 Wheat (USDA-ARS copy)",
      "https://www.ars.usda.gov/ARSUserFiles/30200510/Tawanna-Publisher3/2014%20-%20TAM%20112%20Wheat.pdf"),
     "High (fetched first-hand; PDF text extracted locally). Three corrections: rag_v1/v2 claimed release 2001 and "
     "genes Lr26/Lr34/Yr17/Sr36; my own earlier draft claimed Cmc3/Cmc4 curl-mite genes and the T1AL.1RS "
     "translocation. The registration says 2005, Lr41 plus Gb2/Gb3, and -- most importantly -- that TAM 112 is "
     "SUSCEPTIBLE to stripe rust, which no earlier version of this row stated.",
     "United States (southern Great Plains)"),
]

CORPUS["fungicide_treatment"] = [
    (43, "FRAC Group 3 — DMI / triazole fungicides",
     "FRAC Group 3 is the DMI (DeMethylation Inhibitor) class, also listed as SBI Class I, with the synonyms G1, "
     "Azoles, Triazoles, erg11 and cyp51. Its mechanism is sterol biosynthesis inhibition. Triazoles used against "
     "wheat rust -- propiconazole, tebuconazole, difenoconazole, cyproconazole, prothioconazole, metconazole, "
     "flutriafol, epoxiconazole -- all belong to this single group and share one resistance mechanism, so rotating "
     "between two triazoles is not resistance management.",
     FRAC, "High (verbatim classification confirmed; active-ingredient assignments are standard label knowledge)", "Global"),
    (44, "FRAC Group 11 — QoI / strobilurin fungicides",
     "FRAC Group 11 is described as an inhibitor of respiration in complex III at the Qo-site, with the synonyms C3, "
     "Quinone outside Inhibitors, Strobilurins and cyt-b-gene. Azoxystrobin, pyraclostrobin and trifloxystrobin belong "
     "to this group. Group 11 is a single-site mode of action and is considered high-risk for resistance development "
     "if relied on repeatedly without partners.",
     FRAC, "High (verbatim classification confirmed)", "Global"),
    (45, "FRAC Group 7 — SDHI / carboxamide fungicides",
     "FRAC Group 7 is described as an inhibitor of respiration in complex II at succinate dehydrogenase, with the "
     "synonyms C2, Succinate dehydrogenase inhibitors, Carboxamides and sdh-gene. Fluxapyroxad and bixafen belong to "
     "this group, usually sold pre-mixed with a triazole or strobilurin partner.",
     FRAC, "High (verbatim classification confirmed)", "Global"),
    (46, "Rotating modes of action, not brand names",
     "Fungicides that share the same FRAC mode-of-action group show cross-resistance: once the pathogen population "
     "develops resistance to one, the others in that group lose effectiveness too. Effective resistance management "
     "means alternating between DIFFERENT FRAC groups -- for example a Group 3 triazole with a Group 11 strobilurin, "
     "or using a pre-mix that contains two groups -- rather than simply switching to a different product name that "
     "happens to contain another triazole. In FRAC's own words: 'Fungicides of the same FRAC MoA Group are expected "
     "to demonstrate a degree of cross resistance once field resistance arises. They are thus not seen as suitable "
     "mixing or alternating partners for resistance management purposes.'",
     FRAC,
     "High (fetched first-hand). The staging sheet marked this unverifiable because its cited Crop Protection Network "
     "web-book page renders via JavaScript; the claim is in fact stated verbatim on the FRAC mode-of-action page "
     "itself, which is now the citation.", "Global"),
    (125, "Fungicide resistance management in practice",
     "Fungicides of the same FRAC mode-of-action group are expected to demonstrate a degree of cross resistance once "
     "field resistance arises, and are thus not seen as suitable mixing or alternating partners for resistance "
     "management purposes. In practice: check the FRAC group number on the label rather than the product name, and "
     "alternate between different groups -- for instance a Group 3 triazole with a Group 11 strobilurin -- or use a "
     "pre-mix that genuinely combines two groups. This costs nothing extra.",
     FRAC, "High (quoted verbatim from FRAC, fetched first-hand. Replaces an UNSOURCED placeholder.)", "Global"),
    (151, "Strobilurins are best used preventively",
     "Fungicides in the strobilurin class are best applied when disease is not present and so they would be most "
     "beneficial when used on a preventive basis. Their residual is on the order of 21 days.",
     ("Mississippi Crop Situation (Mississippi State University Extension) — The Fungicides",
      "https://www.mississippi-crops.com/2013/03/19/the-fungicides/"),
     "High (fetched first-hand; replaces a placeholder attribution. The staging sheet's cited WSU URL is a "
     "file-listing page containing no prose on this topic at all.)", "Global"),
    (152, "Triazoles have curative activity, but preventive timing still wins",
     "Even though plant pathologists dislike hearing triazole fungicides called 'curative', they do have the ability "
     "of being curative and can be applied in the presence of disease -- but they perform best when applied prior to "
     "the onset of visible disease symptoms, and they have a more limited residual period, on the order of 14 days. "
     "Importantly, they do not make existing lesions disappear, and in some cases disease symptoms will worsen even "
     "after a fungicide has been applied. Pre-mix products combine a strobilurin plus a triazole (or a strobilurin "
     "plus a carboxamide) to get both properties in one pass.",
     ("Mississippi Crop Situation (Mississippi State University Extension) — The Fungicides",
      "https://www.mississippi-crops.com/2013/03/19/the-fungicides/"),
     "High (fetched first-hand). This corrects an over-simplification I had written: the clean "
     "'strobilurin = protective only, triazole = curative' split is not what the source says, and the caveat that "
     "symptoms can worsen after spraying matters for farmer expectations.", "Global"),
    (153, "Application timing and protection window",
     "Applications at flag leaf emergence (Feekes growth stage 8 / Zadoks growth stage 37) help protect the flag leaf "
     "and reduce yield loss. Fungicide efficacy lasts up to 21-28 days.",
     CPN, "High (verbatim quote confirmed)", "Global"),
    (49, "Why the flag leaf is the timing anchor",
     "The flag leaf is the most important stage for grain fill: that top leaf is responsible for harnessing more than "
     "50 percent of the plant's photosynthetic power from the sun, and about half of the stand's yield potential is "
     "determined at this point. If a disease like powdery mildew, stripe rust or tan spot takes out half of the flag "
     "leaves, a quarter of the crop's yield potential can be lost. The practical target window is when the flag leaf "
     "is 50 percent to fully emerged. This is why fungicide timing is set by growth stage, not by calendar date.",
     ("WinField United — 4 key stages to treat your wheat with fungicides",
      "https://www.winfieldunited.com/news-and-insights/4-key-stages-to-treat-your-wheat-with-fungicides"),
     "High (fetched first-hand; stripe rust is named explicitly in the source). Commercial agronomy content, but the "
     "flag-leaf physiology it states is standard and consistent with the extension sources in this corpus.", "Global"),
    (156, "Variety-rating-based spray decision rule",
     "On a 1-9 stripe rust rating scale: resistant (ratings 1 and 2) and moderately resistant (ratings 3 and 4) "
     "spring wheat varieties are recommended for planting, and varieties with MS and S ratings (6-9) should be "
     "avoided. Separately, fields planted with winter wheat varieties with stripe rust ratings 5 (moderate, M) to 9 "
     "(susceptible, S) may need an early fungicide application at herbicide timing. The single most cost-effective "
     "decision is made at planting, by choosing the variety.",
     WSU_26, "High (fetched first-hand; corrects rag_v3_cited's '0-9 scale, rated 2+ need spray' version, and also "
     "corrects my own earlier draft, which merged the spring-wheat planting recommendation and the winter-wheat "
     "fungicide rule into one statement -- the source states them separately for the two crop types.)",
     "US Pacific Northwest (principle generalizes)"),
    (173, "Severity-based spray threshold",
     "If 2 to 5% rust develops on a susceptible variety, fungicide application is warranted.",
     WSU_SR, "High (verbatim, full page fetched)", "US Pacific Northwest (principle generalizes)"),
    (47, "Pakistan field trial: fungicide rates and relative performance",
     "A two-season Pakistani field trial against wheat stripe rust tested four fungicides: Metiram at 625 g/ha, "
     "Sulphur at 2500 g/ha, Propiconazole at 625 ml/ha and Difenaconazole at 375 g/ha. Maximum disease control was "
     "achieved by Difenaconazole in both rating seasons, 2018-19 (22.2%) and 2019-20 (21.1%), followed by "
     "Propiconazole (21.6% and 20.5%), Sulphur (20.7% and 19.9%) and Metiram (20.1% and 19.4%).",
     ("Pakistan Journal of Phytopathology",
      "https://pjp.pakps.com/index.php/PJP/article/view/760"),
     "High (full article page fetched and confirmed; same country and pathogen as this application's target)", "Pakistan"),
    (48, "Punjab (India) advisory rates for yellow rust",
     "Punjab Agricultural University (PAU) recommends Propiconazole 25 EC at 200 millilitres per acre, or "
     "Trifloxystrobin + Tebuconazole 75 WG at 120 grams per acre, sprayed at 15-day intervals, for yellow rust in "
     "wheat. The second of these pairs a Group 11 strobilurin with a Group 3 triazole in one product, which is "
     "built-in resistance management.",
     ("The Tribune (India) — Punjab Agriculture Department advisory",
      "https://www.tribuneindia.com/news/archive/features/agriculture-department-issues-advisory-to-tackle-yellow-rust-attack-on-wheat-crop-352352"),
     "High (fetched first-hand). Regional news reporting an official advisory, not peer-reviewed. The 'Kandi belt' "
     "districts named in the staging draft (Anandpur Sahib, Ropar, Hoshiarpur) appear nowhere in the article, which "
     "names Patiala and 'semi-hilly areas of the state'; that claim is dropped.", "Punjab, India"),
    # --- Actives, now backed by Kansas State EP130's published efficacy table ---
    (104, "How to read fungicide efficacy ratings",
     "Kansas State University publishes annual foliar fungicide efficacy ratings for wheat diseases, rating each "
     "product against stripe rust and seven other diseases. The rating scale is: E = Excellent, VG = Very Good, "
     "G = Good, F = Fair, P = Poor, NL = Not Labeled, NR = Not Recommended, and '--' = insufficient data to make a "
     "statement about efficacy of this product. Two cautions accompany the table: product efficacy may be reduced in "
     "areas with fungal populations that are resistant to strobilurin fungicides, and efficacy may be significantly "
     "reduced if solo strobilurin products are applied after stripe rust infection has occurred.",
     KSU_EP130, "High (fetched first-hand; PDF text extracted locally). Footnote 3 is stripe-rust-specific and is "
     "the properly-sourced basis for the 'strobilurins are for preventive use' guidance in this corpus.",
     "United States (product labels); ratings are US-registration-specific"),
    (105, "Triazole (FRAC 3) products rated Excellent against stripe rust",
     "In the Kansas State efficacy table, triazole products rated E (Excellent) against stripe rust are: metconazole "
     "8.6% (Caramba 0.75 SL, 10.0-17.0 fl oz/acre, 30-day harvest restriction) and tebuconazole 38.7% (Folicur 3.6 F, "
     "4.0 fl oz/acre, 30-day harvest restriction). The pre-mix prothioconazole 19% + tebuconazole 19% (Prosaro 421 SC, "
     "6.5-8.2 fl oz/acre, 30-day harvest restriction) is also rated E against stripe rust.",
     KSU_EP130, "High (fetched first-hand and read out of the published table)", "United States (product labels)"),
    (111, "Triazole (FRAC 3) products rated Very Good against stripe rust",
     "Rated VG (Very Good) against stripe rust in the Kansas State table: propiconazole 41.8% (Tilt 3.6 EC, 4.0 fl "
     "oz/acre, harvest restriction Feekes 10.5) and prothioconazole 41% (Proline 480 SC, 5.0-5.7 fl oz/acre, 30-day "
     "harvest restriction). Note that Folicur (tebuconazole) is rated NL -- not labeled -- for powdery mildew, "
     "Stagonospora, Septoria and tan spot, so it is a rust-and-head-scab product rather than a broad-spectrum one.",
     KSU_EP130, "High (fetched first-hand and read out of the published table)", "United States (product labels)"),
    (106, "Strobilurin (FRAC 11) products against stripe rust",
     "Solo strobilurin products rated E (Excellent) against stripe rust in the Kansas State table are pyraclostrobin "
     "3.6% (Headline 2.09 EC, 6.0-9.0 fl oz/acre) and picoxystrobin 22.5% (Aproach SC, 6.0-12 fl oz/acre), both with "
     "a Feekes 10.5 harvest restriction. Both ratings carry the explicit caveat that efficacy may be significantly "
     "reduced if solo strobilurin products are applied AFTER stripe rust infection has occurred -- an excellent "
     "rating is a preventive-timing rating.",
     KSU_EP130, "High (fetched first-hand; the caveat is footnote 3 of the same table)", "United States (product labels)"),
    (113, "Mixed-mode pre-mix products rated Excellent against stripe rust",
     "Pre-mixes rated E (Excellent) against stripe rust in the Kansas State table include: propiconazole 11.7% + "
     "azoxystrobin 13.5% (Quilt Xcel 2.2 SE, 10.5-14.0 fl oz/acre); benzovindiflupyr 2.9% + propiconazole 11.9% + "
     "azoxystrobin 10.5% (Trivapro SE, 9.4-13.7 fl oz/acre); fluxapyroxad 2.8% + pyraclostrobin 18.7% + propiconazole "
     "11.7% (Nexicor EC, 7.0-13.0 fl oz/acre); fluxapyroxad 14.3% + pyraclostrobin 28.6% (Priaxor, 4.0-8.0 fl "
     "oz/acre); cyproconazole 7.17% + picoxystrobin 17.94% (Aproach Prima SC, 3.4-6.8 fl oz/acre, 45-day harvest "
     "restriction); and fluoxastrobin 14.8% + flutriafol 19.3% (Preemptor SC, 4.0-6.0 fl oz/acre). Products with "
     "mixed modes of action generally combine triazole and strobilurin active ingredients; Miravis Ace, Nexicor, "
     "Priaxor and Trivapro include carboxamide (SDHI) active ingredients.",
     KSU_EP130, "High (fetched first-hand and read out of the published table, including footnote 6)",
     "United States (product labels)"),
    (107, "Mixed-mode pre-mix products rated Very Good against stripe rust",
     "Rated VG against stripe rust in the Kansas State table: tebuconazole 22.6% + trifloxystrobin 22.6% (Absolute "
     "Maxx SC, 5.0 fl oz/acre, 35-day harvest restriction); prothioconazole 16.0% + trifloxystrobin 13.7% (Delaro 325 "
     "SC, 8.0 fl oz/acre); prothioconazole 10.8% + trifloxystrobin 32.3% (Stratego YLD, 4.0 fl oz/acre); and "
     "propiconazole 11.4% + pydiflumetofen 13.7% (Miravis Ace SE, 13.7 fl oz/acre). The trifloxystrobin + "
     "tebuconazole pairing is the same combination recommended by Punjab Agricultural University in India, though at "
     "a different formulation and rate.",
     KSU_EP130, "High (fetched first-hand and read out of the published table)", "United States (product labels)"),
    (109, "Applying US efficacy ratings outside the US",
     "The Kansas State ratings and rates are tied to US product registrations and are expressed in fluid ounces per "
     "acre. They are useful for judging which ACTIVE INGREDIENTS work well against stripe rust, but the rates and "
     "product names do not transfer. For Pakistan and India, use the locally sourced figures in this corpus: the "
     "Bahauddin Zakariya University field trial (metiram, sulphur, propiconazole, difenaconazole) and the Punjab "
     "Agricultural University advisory (propiconazole 25 EC, trifloxystrobin + tebuconazole 75 WG). Always follow the "
     "local product label -- it is the applicator's legal responsibility to read and follow all current label "
     "directions.",
     KSU_EP130, "High (the label-responsibility statement is quoted from the same source; the cross-reference is "
     "to other verified rows in this corpus)", "Cross-regional guidance"),
]

CORPUS["biological_cultural_control"] = [
    (66, "Pakistani endophytic bacteria at seedling stage",
     "A study of indigenous endophytic bacteria isolated from wheat in Pakistan screened strains against stripe rust. "
     "At the seedling stage under greenhouse conditions, applied 24 hours before inoculation (protective use), "
     "Paenibacillus xylanexedens 7A showed a control efficacy of 87.77% and Bacillus megaterium 6A showed 86.94%.",
     PK_ENDO, "High (full article fetched; Pakistani-led research on the exact target pathogen)", "Pakistan"),
    (67, "The same strains at adult-plant stage",
     "Under semi-field conditions at the adult-plant stage, with the same protective 24-hour-before application, "
     "Bacillus megaterium 6A showed the maximum reduction in disease severity at 65.16%, followed by Paenibacillus "
     "xylanexedens 7A at 61.11%. Efficacy is therefore substantially lower on adult plants in the field than on "
     "seedlings in a greenhouse -- greenhouse numbers should not be quoted to a farmer as field expectations.",
     PK_ENDO, "High (full article fetched and confirmed)", "Pakistan"),
    (68, "Protective beats curative for biological control too",
     "For these endophytic strains, curative application 24 hours AFTER inoculation was consistently less effective "
     "than protective application 24 hours before. Curative figures were 84.47% (P. xylanexedens 7A) and 82.07% "
     "(B. megaterium 6A) at seedling stage, falling to 46.07% (6A) and 44.47% (7A) at adult-plant stage. The gap "
     "widens sharply on adult plants, which is where it matters in the field. This mirrors the protective-versus-"
     "curative distinction seen with chemical fungicides.",
     PK_ENDO, "High (fetched first-hand; the seedling curative figure for strain 7A, 84.47%, was missing from both "
     "the staging sheet and my earlier draft)", "Pakistan"),
    (122, "Bacillus subtilis and other bacterial biocontrol agents",
     "Screening of indigenous endophytic bacteria against wheat stripe rust in Pakistan identified five strains with "
     "biocontrol potential: Serratia marcescens 3A, Bacillus megaterium 6A, Paenibacillus xylanexedens 7A, Bacillus "
     "subtilis 11A, and Staphylococcus agentis 15A. Biological control is a supplement to resistant varieties and "
     "well-timed fungicide under heavy pressure, not a replacement for them, and like chemical fungicides it works "
     "far better applied preventively than curatively.",
     PK_ENDO, "High (strain list quoted verbatim, fetched first-hand. Replaces an UNSOURCED placeholder; the "
     "efficacy percentage and cost per hectare invented in rag_v1/v2 remain removed.)", "Pakistan"),
    (63, "Nitrogen rate is a real tradeoff",
     "Nitrogen nutrition is known to affect the level of stripe rust infection, with higher nitrogen associated with "
     "increased disease severity. Different mechanisms have been suggested: some studies attribute it to the "
     "increased crop density and canopy density that nitrogen fertilisation creates. Managing stripe rust risk means "
     "reducing environmental risk factors and applying fungicides tactically if required -- nitrogen management is "
     "one of those environmental risk factors. This is a tradeoff to manage, not a reason to under-fertilise.",
     ("Effect of stripe rust on the yield response of wheat to nitrogen, The Crop Journal",
      "https://www.sciencedirect.com/science/article/pii/S2214514114000397"),
     "High (fetched from the PDF you supplied; text extracted locally). The canopy-density mechanism I earlier "
     "flagged as unsupported IS discussed in the paper, but as a suggested mechanism rather than a settled one.",
     "Global"),
    (127, "Nitrogen management practice",
     "Disease levels rise with nitrogen rate: in trials the stripe rust disease index was greatest at the highest "
     "nitrogen level tested (270 kg/ha), and the disease index was more affected by nitrogen level than incidence "
     "was. Avoid excessive late nitrogen, which pushes a dense canopy into grain filling when stripe rust is most "
     "damaging. This is a tradeoff to manage, not a reason to under-fertilise -- growing a resistant variety is what "
     "lets you fertilise normally.",
     ("Effects of Nitrogen and Intercropping on Wheat Powdery Mildew and Stripe Rust (PMC7943856)",
      "https://pmc.ncbi.nlm.nih.gov/articles/PMC7943856/"),
     "High (nitrogen-response figures quoted verbatim, fetched first-hand. Replaces an UNSOURCED placeholder.)", "Global"),
    (64, "Intercropping and nitrogen level together",
     "In wheat intercropping research, the incidence and disease index of powdery mildew and stripe rust in "
     "monocropped and intercropped wheat displayed an increasing trend as the levels of nitrogen increased, and the "
     "disease index was more affected by nitrogen levels than incidence was. Disease levels were at their greatest in "
     "plants at the N3 level (270 kg/ha). Relative to the zero-nitrogen control, N1-N3 treatments increased the "
     "stripe rust disease index by 22.9-45.9% in monocropped plots and 19.2-102.7% in intercropped plots.",
     ("Effects of Nitrogen and Intercropping on Wheat Powdery Mildew and Stripe Rust (PMC7943856)",
      "https://pmc.ncbi.nlm.nih.gov/articles/PMC7943856/"),
     "High (fetched first-hand; the N3 rate of 270 kg/ha and the per-treatment percentage increases were missing "
     "from both the staging sheet and my earlier draft)", "Global"),
    (158, "Control volunteer wheat and grassy weeds (the green bridge)",
     "Managing grassy weeds and volunteer wheat can help reduce the local population of early-season stripe rust and "
     "lower the risk of fall infections. These hosts are the 'green bridge' that carries the fungus between crops -- "
     "removing them removes the local inoculum reservoir.",
     CPN, "High (verbatim quote confirmed)", "Global"),
    (157, "Planting date",
     "Stripe rust risk can be reduced by not planting winter wheat early. In the United States this is expressed as "
     "planting after the local Hessian fly-free date. Outside the US that specific date system does not apply, but the "
     "underlying principle does: earlier planting means a longer window of green tissue exposed to autumn infection.",
     CPN, "High (verbatim; US-specific framing flagged explicitly)", "United States (principle generalizes)"),
    (123, "Cultural control practices",
     "Two cultural measures are specifically documented for stripe rust: managing grassy weeds and volunteer wheat, "
     "which reduces the local population of early-season stripe rust, and avoiding very early planting of winter "
     "wheat. Both work by cutting the amount of inoculum the crop starts the season with. They lower risk; they do "
     "not substitute for a resistant variety under real epidemic pressure.",
     CPN, "High (both practices quoted verbatim from Crop Protection Network, fetched first-hand. Replaces an "
     "UNSOURCED placeholder; the '50% efficacy' and cost figures invented in rag_v1/v2 remain removed.)", "Global"),
    (120, "Integrated rust management",
     "No single measure controls stripe rust on its own. WSU's stripe rust management guidance combines resistant "
     "varieties (all-stage, adult-plant or high-temperature adult-plant resistance), seed treatments plus foliar "
     "fungicides, early-spring scouting, volunteer wheat and grassy weed management, avoiding very early planting, "
     "and irrigation management to minimise leaf wetness duration. Variety choice is the primary pillar because it "
     "is the one decision that costs nothing per season and cannot be mistimed.",
     WSU_SR, "High (the practice list is from the WSU stripe rust page, fetched first-hand. Replaces an UNSOURCED "
     "placeholder; the '95% efficacy' and cost figures invented in rag_v1/v2 remain removed.)", "Global"),
]

CORPUS["severity_assessment"] = [
    (200, "The modified Cobb's scale -- how rust severity is scored",
     "Rust severity is recorded as PER CENT INFECTION using the modified Cobb's scale (Peterson et al., 1948). The "
     "scale pairs a reaction type with a response value: O = 0.0, no visible infection; R = 0.2, necrotic areas with "
     "or without uredia; MR = 0.4, necrotic areas with small uredia; X = 0.6, variable sized uredia with necrosis or "
     "chlorosis and fully susceptible; MS = 0.8, medium sized uredia with no necrosis but some chlorosis; S = 1.0, "
     "large sized uredia with no necrosis and chlorosis. This is the scale behind almost every severity number in the "
     "rust literature, including the Multan fungicide trial in this corpus.",
     COBB, "High (fetched first-hand; PDF text extracted locally). Table 1 quoted in full. The scale is the standard "
     "cereal rust scoring method and is applied to all three rusts; this particular paper applied it to stem rust.",
     "Global (standard method)"),
    (201, "How to read a rust score like '60S' or '10R'",
     "A field rust score combines two things: a severity percentage from the modified Cobb's scale, and a host "
     "response letter. So '60S' means 60% severity with a susceptible response, and '10R' means 10% severity with a "
     "resistant response. Both parts matter -- 10% with a susceptible response on a variety at flag leaf is a "
     "different situation from 10% with a resistant response. Worked examples in this corpus: HD2967 scored 60S "
     "against stripe rust pathotype 110S119 at the adult plant stage, while the donor Trinakria scored 10R.",
     COBB, "High (the two components are from the Cobb's scale table, fetched first-hand; the 60S/10R examples are "
     "quoted from the HD2967 paper, also verified). The combined-notation explanation is composed from those two "
     "verified sources rather than quoted from one.", "Global (standard method)"),
    (202, "How often to score, and what the numbers mean in practice",
     "Rust severity should be recorded at weekly intervals from first appearance of symptoms -- in the cited study, "
     "severity for each plot was recorded every seven days from disease appearance. Weekly scoring matters because "
     "the fungus can complete a generation in as few as 10 days, so a fortnightly interval can miss an epidemic "
     "building. For reference on what the numbers look like in an untreated crop, the unsprayed plots in that study "
     "ranged from 2.74% to 47.48% severity over a season.",
     COBB, "High (fetched first-hand). The 10-day generation time is from the Crop Protection Network row in this "
     "corpus. Note the severity range quoted is from a stem rust trial in Gujarat, India.", "Global (standard method)"),
    (203, "Pakistan's Relative Resistance Index (RRI)",
     "Pakistani variety evaluations report a Relative Resistance Index (RRI) rather than a raw severity percentage. "
     "On this index an acceptable RRI is 5, and a desirable RRI for leaf and yellow rust is 7 and above. Worked "
     "example: BARS-09 was rated RRI 9 and 7.1 for yellow rust and 5 and 9 for leaf rust by the Crop Disease "
     "Research Programme, Islamabad -- i.e. desirable for yellow rust, borderline-to-good for leaf rust.",
     ("Sajid-ur-Rahman et al. 2012, J. Agric. Res. 50(2) — BARS-09 variety release paper",
      "https://www.researchgate.net/publication/336818053_BARS-09"),
     "High (fetched from the PDF supplied in Content/; text extracted locally). Directly relevant: this is the scale "
     "Pakistani variety recommendations are actually published on.", "Pakistan"),
    (204, "Variety resistance rating scale (1-9)",
     "Separate from in-season severity, varieties carry a standing stripe rust rating on a 1-9 scale. Resistant "
     "(ratings 1 and 2) and moderately resistant (ratings 3 and 4) spring wheat varieties are recommended for "
     "planting, and varieties with MS and S ratings (6-9) should be avoided. Fields planted with winter wheat "
     "varieties rated 5 (moderate) to 9 (susceptible) may need an early fungicide application at herbicide timing. "
     "Do not confuse this standing varietal rating with an in-season Cobb's severity percentage -- they are "
     "different scales answering different questions.",
     WSU_26, "High (quoted verbatim from WSU, fetched first-hand). The spring/winter distinction is preserved from "
     "the source.", "US Pacific Northwest (principle generalizes)"),
]

CORPUS["spray_operations"] = [
    (210, "How much water to mix -- the missing number",
     "Punjab Agricultural University recommends all wheat yellow rust sprays be applied in 200 litres of water per "
     "acre. This is the figure that turns a product dose into an actual tank mix. Cross-check: 200 ml of "
     "propiconazole 25 EC in 200 litres of water is the same concentration as the 1 ml per litre knapsack rate "
     "reported independently in Indian field trials -- the two recommendations agree, which is a good sign the "
     "figure is right.",
     ("Punjab Agricultural University Package of Practices, as reported by Global Agriculture quoting "
      "Dr Narpinderjit Kaur Dhillon, Head of Plant Pathology, PAU",
      "https://www.global-agriculture.com/india-region/survey-wheat-crop-for-timely-management-of-yellow-rust/"),
     "High for the 200 L/acre figure (fetched first-hand, attributed to PAU's Head of Plant Pathology). The "
     "concentration equivalence is arithmetic on two independently verified figures in this corpus.",
     "Punjab, India (check local extension before applying elsewhere)"),
    (211, "Local brand names -- Indian Punjab",
     "Farmers buy brands, not active ingredients. For wheat yellow rust in Indian Punjab, PAU names: propiconazole "
     "25 EC sold as Tilt, Shine, Bumper, Compas, Stilt or Markzole, at 200 ml/acre; Nativo 75 WG (trifloxystrobin + "
     "tebuconazole) at 120 g/acre; Caviet 25 WG (tebuconazole) at 200 g/acre; Opera 18.3 SE (pyraclostrobin + "
     "epoxiconazole); and Custodia 320 SC. All are applied in 200 litres of water per acre, sprayed immediately on "
     "observing yellow rust infection. The Nativo dose here matches the 120 g/acre in the separate Punjab "
     "Agriculture Department advisory in this corpus.",
     ("Punjab Agricultural University Package of Practices, as reported by Global Agriculture quoting "
      "Dr Narpinderjit Kaur Dhillon, Head of Plant Pathology, PAU",
      "https://www.global-agriculture.com/india-region/survey-wheat-crop-for-timely-management-of-yellow-rust/"),
     "High (fetched first-hand). Doses for Opera and Custodia were not stated in the source and are deliberately "
     "left blank rather than guessed.", "Punjab, India"),
    (212, "Local brand names and doses -- Pakistan",
     "Pakistani rust guidance lists: propiconazole (Tilt, Syngenta) 200 ml/acre; azoxystrobin + difenoconazole "
     "(Amistar, Rekado) 200 ml/acre; triadimefon 100 g/acre; trifloxystrobin + tebuconazole (Nativo, Bayer) "
     "65 g/acre; flutriafol + tebuconazole (Topguard Swat) 200 ml/acre; difenoconazole 200 ml/acre; and sulphur "
     "500 g/acre.",
     ("Fasal Bachao — Wheat Rust Diseases and their Control (Pakistan)",
      "https://fasalbachao.com/wheat-rust-control/"),
     "Medium. Fetched first-hand, but this is a commercial agricultural advisory site, not an official government "
     "or peer-reviewed source, and it does not distinguish between yellow, brown and stem rust. IMPORTANT "
     "DISCREPANCY: it gives Nativo 75 WG at 65 g/acre, while PAU in Indian Punjab gives 120 g/acre for the same "
     "product -- nearly double. Do not average these or pick one; follow the label registered in your own country.",
     "Pakistan"),
    (213, "Seed treatment options",
     "Pakistani rust guidance also lists seed treatments, which act before the crop is ever exposed: difenoconazole "
     "at 1 ml/kg seed, thiophanate methyl at 2 g/kg seed, and imidacloprid + tebuconazole at 4 ml/kg seed. Seed "
     "treatment is a different decision from foliar spraying -- it is made at sowing, not in response to symptoms.",
     ("Fasal Bachao — Wheat Rust Diseases and their Control (Pakistan)",
      "https://fasalbachao.com/wheat-rust-control/"), "Medium (fetched first-hand; commercial advisory source, no rust type distinguished)", "Pakistan"),
    (214, "Spray only the affected patches, and do not spray too early or too late",
     "Pakistani rust guidance is explicit that chemical control should be considered as the secondary option, after "
     "resistant varieties, that fungicides should be applied only on patches rather than blanket-sprayed, and that "
     "too early or too late application of fungicides is not recommended. Punjab (Pakistan) Agriculture Department "
     "guidance likewise advises inspecting crops regularly and applying fungicide only on affected areas after "
     "consulting local agricultural experts.",
     ("Fasal Bachao — Wheat Rust Diseases and their Control (Pakistan)",
      "https://fasalbachao.com/wheat-rust-control/"),
     "Medium (fetched first-hand; commercial advisory source). Consistent with the threshold and growth-stage "
     "timing rules independently verified elsewhere in this corpus.", "Pakistan"),
    (215, "Pre-harvest interval: Pakistan's official figures, and other countries' labels",
     "For PAKISTAN, the Punjab Agriculture Department's official sheets of February 2026 give the waiting periods "
     "for the rust fungicides it recommends: propiconazole 25% EC 30 days, triadimefon 25% WP 15-20 days, "
     "azoxystrobin + difenoconazole 325 SC 28 days, tebuconazole + trifloxystrobin 75% WG 30-40 days (see the two "
     "Punjab official rows). For INDIA, registered pre-harvest intervals are recorded from the official CIB&RC list "
     "-- see the registered-PHI row. US label values (Kansas State EP130: 30 days for tebuconazole and "
     "prothioconazole+tebuconazole, 45 days for cyproconazole+picoxystrobin) must not be transferred to a South Asian "
     "product. The original wheat_rust_treatment.csv listed 35 days for every product, which is not a real figure. "
     "The label of the product actually used is final.",
     ("Punjab Agriculture Department official sheets (Feb 2026) for Pakistan; Kansas State University Extension "
      "EP130 for the US values", "https://www.plantpath.k-state.edu/extension/wheat-and-forages/documents/Fungicide-Efficacy-Ratings-for-Wheat-EP130.pdf"),
     "High. Pakistani values read first-hand from the two official Punjab sheets; US values from EP130.",
     "Cross-regional guardrail"),
    (216, "A verified pre-harvest interval for propiconazole on wheat",
     "The FAO/WHO Joint Meeting on Pesticide Residues records a registered use pattern for propiconazole on WHEAT in "
     "Spain: EC 100 formulation, 1 application, 3-5 g ai/hl, 0.125 kg ai/ha, with a PHI of 15 days. This is a real, "
     "officially recorded pre-harvest interval for wheat -- unlike the uniform 35 days invented in the original "
     "wheat_rust_treatment.csv. Scope caveat: 15 days is Spain's registered GAP, not an Indian or Pakistani label "
     "value, and PHI is set per country per product. Use it as an order-of-magnitude sanity check, not as the "
     "answer; read the PHI off the label of the product actually in hand.",
     ("FAO/WHO Joint Meeting on Pesticide Residues (JMPR) — Propiconazole evaluation, USE PATTERN table",
      "https://www.fao.org/fileadmin/templates/agphome/documents/Pests_Pesticides/JMPR/Evaluation94/propicon.pdf"),
     "High (fetched first-hand; PDF text extracted locally from the JMPR use-pattern table). Do NOT confuse this "
     "15-day PHI with the 15-day SPRAY INTERVAL recommended by PAU -- they are different quantities that happen to "
     "share a number.", "Spain (registered GAP); indicative only elsewhere"),
    (217, "How often to scout -- twice a week from tillering",
     "Crop scouting at least twice a week, beginning at tillering, is essential for timely intervention against "
     "stripe rust. This is more frequent than the weekly interval often assumed, and it reflects how fast the "
     "pathogen cycles: a new generation of spores can be produced in as few as 10 days.",
     ("Carmona, Sautua, Perez-Hernandez & Reis 2020 — Role of Fungicide Applications on the Integrated "
      "Management of Wheat Stripe Rust",
      "https://pmc.ncbi.nlm.nih.gov/articles/PMC7296138/"),
     "High (fetched first-hand). This CORRECTS the 'scout weekly' guidance I had composed earlier in this corpus "
     "from a general principle -- the peer-reviewed recommendation is twice weekly from tillering.", "Global"),
    (218, "An incidence-based spray threshold",
     "As well as severity-percentage thresholds, an incidence-based threshold is used: apply when stripe rust "
     "incidence reaches approximately 10-35 leaves per 100 affected, with the exact figure varying by region. "
     "Timing should consider cultivar susceptibility, environmental conditions and inoculum pressure rather than a "
     "single fixed approach, and flag leaf emergence (GS 37-39) is frequently recommended as the growth-stage anchor.",
     ("Carmona, Sautua, Perez-Hernandez & Reis 2020 — Role of Fungicide Applications on the Integrated "
      "Management of Wheat Stripe Rust",
      "https://pmc.ncbi.nlm.nih.gov/articles/PMC7296138/"), "High (fetched first-hand). Complements, rather than replaces, the 2-5% severity threshold from WSU "
     "and the 1-5% threshold from Alberta Grains -- these are different measurement bases.", "Global"),
    (219, "One spray or two on a susceptible variety",
     "Application frequency depends on inoculum pressure, the resistance level of the sown cultivar, the timing of "
     "disease appearance, and the environment predisposing epidemic development. In Argentine trials, two "
     "applications of mixture fungicides on susceptible varieties significantly reduced disease intensity compared "
     "with single applications. On a susceptible variety under pressure, budgeting for two sprays is the realistic "
     "assumption.",
     ("Carmona, Sautua, Perez-Hernandez & Reis 2020 — Role of Fungicide Applications on the Integrated "
      "Management of Wheat Stripe Rust",
      "https://pmc.ncbi.nlm.nih.gov/articles/PMC7296138/"), "High (fetched first-hand)", "Argentina (trial); principle general"),
    (220, "How real is fungicide resistance in the rusts?",
     "Important nuance on resistance management: the risk of fungicide resistance in RUST pathogens specifically is "
     "assessed as low for QoIs (Group 11) and even lower for DMIs (Group 3), with no cases of control failure "
     "reported apart from one isolated report of loss of triadimefon sensitivity. Alternating active ingredients and "
     "monitoring sensitivity remain recommended as part of integrated management. So rotation is still good "
     "practice, but rust is not a high-resistance-risk pathogen in the way some others are, and fear of resistance "
     "is not a reason to avoid an otherwise justified spray.",
     ("Carmona, Sautua, Perez-Hernandez & Reis 2020 — Role of Fungicide Applications on the Integrated "
      "Management of Wheat Stripe Rust",
      "https://pmc.ncbi.nlm.nih.gov/articles/PMC7296138/"),
     "High (fetched first-hand). This TEMPERS the strong FRAC-rotation framing elsewhere in this corpus, which was "
     "drawn from FRAC's general cross-resistance principle rather than from rust-specific evidence. Both are "
     "retained deliberately: the general principle, and the rust-specific caveat.", "Global"),
    (250, "Registered pre-harvest intervals for wheat yellow rust in India",
     "Official CIB&RC registered label claims give these waiting periods for wheat rust: tebuconazole 38.39% "
     "SC = 5 days; kresoxim-methyl 44.3% SC = 25 days; propiconazole 25% EC = 30 days; azoxystrobin 18.2% + "
     "difenoconazole 11.4% SC = 35 days; tebuconazole 50% + trifloxystrobin 25% WG (Nativo) = 40 days; tebuconazole "
     "25% WG = 41 days; azoxystrobin 7.1% + propiconazole 11.9% SE = 45 days; pyraclostrobin 133 g/l + "
     "epoxiconazole 50 g/l SE = 47 days; azoxystrobin 18.2% + cyproconazole 7.3% SC = 50 days; picoxystrobin 7.05% "
     "+ propiconazole 11.7% SC = 52 days; and fluxapyroxad 167 g/l + pyraclostrobin 333 g/l SC = 55 days. The "
     "spread is enormous -- 5 days to 55 days -- so PHI is a genuine product-selection criterion when harvest is "
     "close, not a formality.",
     ("CIB&RC / Directorate of Plant Protection, Quarantine & Storage — Major Uses of Pesticides: Fungicides, "
      "31.03.2024 (official registered label claims for India)",
      "https://ppqs.gov.in/divisions/cib-rc/major-uses-of-pesticides"),
     "High (read directly from the official CIB&RC list supplied in Content/; extracted with pypdf). This REPLACES "
     "the guardrail row that previously said no South Asian PHI was established, and definitively refutes the "
     "uniform 35-day PHI in the original wheat_rust_treatment.csv. CORRECTED Dec 2026 against the same list: the "
     "47-day and 55-day entries had been credited to the product listed just above them in the PDF "
     "(pymetrozine + thiamethoxam + hexaconazole, and fluopyram + tebuconazole, neither of which is registered on "
     "wheat); propiconazole 25% EC and two missing registrations were added.", "India (registered label claims)"),
    (251, "Propiconazole 25 EC is registered in India for wheat yellow rust",
     "The CIB&RC registered label claims for propiconazole 25% EC on wheat cover stripe (yellow) rust, leaf "
     "(brown) rust, stem rust and Karnal bunt, each at 500 g/ha formulation (125 g a.i./ha) in 750 litres of water, "
     "with a 30-day waiting period. Punjab Agricultural University's recommendation of 200 ml per acre for yellow "
     "rust is about 495 ml per hectare, in line with that registered rate.",
     ("CIB&RC / Directorate of Plant Protection, Quarantine & Storage — Major Uses of Pesticides: Fungicides, "
      "31.03.2024 (official registered label claims for India)",
      "https://ppqs.gov.in/divisions/cib-rc/major-uses-of-pesticides"),
     "High (read directly from the official CIB&RC list in Content/). CORRECTED Dec 2026: an earlier version of "
     "this row said rust was not a registered wheat claim for propiconazole in India. The extraction had stopped "
     "at the first wheat line (Karnal bunt); the list continues with leaf rust, stem rust and stripe/yellow rust at "
     "the same rate.", "India"),
    (252, "Registered drone application volume",
     "The CIB&RC list includes separate registered entries for drone application on wheat rust. Pyraclostrobin "
     "133 g/l + epoxiconazole 50 g/l SE at 750 ml/ha formulation (137.25 g a.i./ha) is registered for yellow rust "
     "with 25 litres of water per hectare when a drone is the spraying equipment, versus 500 litres per hectare for "
     "conventional spraying; the waiting period is 47 days either way. Azoxystrobin 18.2% + cyproconazole 7.3% SC "
     "at 1 litre/ha formulation is registered for wheat rust and powdery mildew with 500 litres per hectare by "
     "knapsack sprayer or 20 litres per hectare by drone, with a 50-day waiting period. Spray volume is "
     "equipment-dependent, and a drone volume cannot be inferred from a knapsack recommendation.",
     ("CIB&RC / Directorate of Plant Protection, Quarantine & Storage — Major Uses of Pesticides: Fungicides, "
      "31.03.2024 (official registered label claims for India)",
      "https://ppqs.gov.in/divisions/cib-rc/major-uses-of-pesticides"),
     "High (read directly from the official CIB&RC list supplied in Content/). CORRECTED Dec 2026: the 25 l/ha "
     "drone entry had been credited to pymetrozine + thiamethoxam + hexaconazole, the product listed just above it "
     "in the PDF, which is registered for paddy only.", "India"),
    (253, "Registered seed treatments for wheat in India",
     "CIB&RC registered wheat seed treatments include: carbendazim 50% WP at 2 g/kg seed for loose smut (wet slurry, "
     "1 litre per 10 kg seed); carboxin 75% WP at 2-2.5 g/kg seed for flag smut; difenoconazole 3% WS for loose "
     "smut; tebuconazole 5.4% w/w FS at 0.18 g per 10 kg seed for loose and flag smut; carboxin 17.5% + thiram "
     "17.5% FF at 25-30 g for loose smut; and trifloxystrobin 10% + difenoconazole 12.5% + sulfur 3% SC for loose "
     "smut. These target smuts and seed-borne disease -- not rust, which is an in-season foliar problem.",
     ("CIB&RC / Directorate of Plant Protection, Quarantine & Storage — Major Uses of Pesticides: Fungicides, "
      "31.03.2024 (official registered label claims for India)",
      "https://ppqs.gov.in/divisions/cib-rc/major-uses-of-pesticides"), "High (read directly from the official CIB&RC list supplied in Content/). Included because seed "
     "treatment is a routine wheat decision even though it does not address stripe rust.", "India"),
    (221, "PPE and re-entry guidance is NOT established in this corpus",
     "This corpus does NOT contain verified personal protective equipment or re-entry interval guidance for any of "
     "the fungicides listed. Searches of accessible sources returned only generic statements that PPE should be "
     "worn. Do not infer PPE or re-entry requirements from anything in this dataset -- they are on the product "
     "label and in national pesticide handling regulations, and they differ by product and formulation.",
     ("No verified source located; recorded as a known gap", ""),
     "High as a statement of what is NOT known. Written as a guardrail row so a PPE or re-entry query retrieves an "
     "explicit 'not established here, check the label' rather than a plausible-sounding invention.",
     "Cross-regional guardrail"),
]

CORPUS["variety_agronomy"] = [
    (230, "Sowing window and why sowing date matters",
     "PAU's sowing periods for wheat in Punjab: 4th week of October to 4th week of November for most varieties "
     "(PBW 872, PBW 826, PBW 824, Sunehri/PBW 766, DBW 187, HD 3226, Unnat PBW 343, PBW 725, PBW 677, HD 3086); "
     "2nd to 4th week of November for PBW RS1 and Unnat PBW 550; 4th week of October to 1st week of November for the "
     "durum varieties WHD 943 and PDW 291; 4th week of November to 4th week of December for late-sown PBW 771 and "
     "PBW 752; and the first fortnight of January for very-late-sown PBW 757. Sowing should not be pushed too early "
     "(before the 4th week of October) so the crop escapes high temperature near maturity. Delayed sowing causes a "
     "gradual decline in yield -- a delay of one week from optimum sowing reduces wheat yield by about 150 kg per "
     "acre.",
     ("Punjab Agricultural University — Package of Practices for Crops of Punjab, Rabi 2025-26, Wheat chapter",
      "https://pau.edu/content/ccil/pf/pp_rabi.pdf"), "High (read directly from the PDF you supplied; extracted with pypdf). The 150 kg/acre per week penalty "
     "is the single most useful number here for a farmer deciding whether to wait.", "Punjab, India"),
    (231, "Seed rate",
     "For conventional sowing, use a seed rate of 45 kg per acre for PBW 869 and Unnat PBW 550, and 40 kg per acre "
     "for all other varieties. In case of sowing with a Happy Seeder, use 50 kg seed per acre for Unnat PBW 550 and "
     "45 kg for all other varieties. The seed should be cleaned and graded thoroughly before sowing.",
     ("Punjab Agricultural University — Package of Practices for Crops of Punjab, Rabi 2025-26, Wheat chapter",
      "https://pau.edu/content/ccil/pf/pp_rabi.pdf"), "High (verbatim from the PDF you supplied). Note the seed rate depends on BOTH the variety and the "
     "sowing machinery -- a distinction the earlier corpus did not capture at all.", "Punjab, India"),
    (232, "Varieties to be careful with -- yellow rust",
     "Not every recommended Punjab variety is safe from yellow rust. HD 3086 (2015) is SUSCEPTIBLE to new races of "
     "yellow rust and moderately susceptible to brown rust, despite still being widely grown. DBW 222 (2020) is "
     "MODERATELY SUSCEPTIBLE to yellow rust, and PAU explicitly advises avoiding its cultivation in the "
     "sub-mountainous area -- which is precisely the zone where yellow rust pressure is highest. Anyone growing "
     "either should scout accordingly and budget for a spray.",
     ("Punjab Agricultural University — Package of Practices for Crops of Punjab, Rabi 2025-26, Wheat chapter",
      "https://pau.edu/content/ccil/pf/pp_rabi.pdf"), "High (read directly from the PDF you supplied). This is the most decision-relevant content in the "
     "chapter and was absent from every earlier version of this dataset.", "Punjab, India"),
    (233, "Varieties resistant to yellow rust",
     "PAU lists these Punjab varieties as RESISTANT (not merely moderately resistant) to yellow rust: HD 3226, "
     "Unnat PBW 550, PBW 725, PBW Biscuit 1, PBW Zinc 2, PBW RS1, PBW 757, and the durum varieties WHD 943 and "
     "PDW 291. A further twelve, including PBW 872, PBW 826, DBW 187, Sunehri (PBW 766) and Unnat PBW 343, are "
     "moderately resistant. Moderate resistance slows an epidemic rather than preventing it, and does not remove the need to "
     "scout.",
     ("Punjab Agricultural University — Package of Practices for Crops of Punjab, Rabi 2025-26, Wheat chapter",
      "https://pau.edu/content/ccil/pf/pp_rabi.pdf"), "High (compiled from the per-variety descriptions read directly from the PDF you supplied). Full "
     "per-variety detail is in variety_agronomy_table.csv.", "Punjab, India"),
    (234, "Grow more than one variety",
     "PAU's standing advice is to grow recommended varieties and not depend upon a single variety, and to select "
     "varieties according to the time of sowing. Growing a mix spreads the risk that any one resistance gene is "
     "overcome -- the failure mode that ended PBW 343, HD 2967 and Inqilab-91 as reliable varieties.",
     ("Punjab Agricultural University — Package of Practices for Crops of Punjab, Rabi 2025-26, Wheat chapter",
      "https://pau.edu/content/ccil/pf/pp_rabi.pdf"), "High (the advice is verbatim from the PDF you supplied; the worked examples are from verified rows "
     "elsewhere in this corpus).", "Punjab, India"),
    (235, "Variety agronomy verified elsewhere in this corpus",
     "Two further varieties carry verified agronomy from other sources. BARS-09 (rainfed/barani Punjab, Pakistan): "
     "matures in 170-175 days, high tillering capacity, 41.17 g 1000-grain weight, best at 100 kg/ha seed rate with "
     "NPK 90-60-30 kg/ha, drought tolerant and resistant to leaf, yellow and stem rusts. For DBW 187, note that PAU "
     "gives 104 cm height, about 153 days to maturity, 22.6 quintals/acre and MODERATE yellow rust resistance -- "
     "which differs from the 142-145 days, 100 cm and plain 'resistant to yellow rust' reported by agricultural "
     "news citing ICAR. Prefer the PAU figures for Punjab.",
     ("Cross-reference: BARS-09 release paper and the PAU Package of Practices, both read first-hand", ""),
     "High. Records a genuine source conflict on DBW 187 rather than silently picking one set of numbers.",
     "Pakistan (rainfed) and Punjab, India"),
]

CORPUS["general_agronomy"] = [
    (260, "PAU's in-season yellow rust advisory -- the operational protocol",
     "Observe the wheat fields for appearance of yellow rust. As soon as the disease appears, spray the crop with "
     "Taqat at 300 g, or Caviet at 200 g, or Nativo at 120 g, or Impact Xtra, or Opera, or Custodia, or Tilt or "
     "Shine or Bumper or Stilt or Compass or Markzole at 200 ml, in 200 litres of water per acre. Repeat the spray "
     "at 15 days interval. This is the complete operational instruction: scout, then on first appearance choose one "
     "product, mix in 200 litres of water per acre, and repeat after 15 days.",
     ("Punjab Agricultural University — Farm Operations for the Month of February, Wheat",
      "https://pau.edu/content/extserv/fo/2.pdf"),
     "High (read directly from PAU's own February Farm Operations PDF supplied in Content/). This UPGRADES the "
     "earlier Punjab spray rows, which reached the same figures through news reporting and a third-party summary -- "
     "the primary source now confirms them and adds Taqat (300 g) and Impact Xtra to the product list.",
     "Punjab, India"),
    (261, "Irrigation schedule through the season",
     "January: apply the second irrigation to wheat sown during November and the first irrigation to wheat sown "
     "during December; apply the second dose of nitrogen with the first irrigation to late sown wheat. April: the "
     "last irrigation to wheat sown after 5 December should be given up to 10 April, and irrigation should be "
     "avoided on windy or stormy days -- a wet, top-heavy crop lodges in wind.",
     ("Punjab Agricultural University — Farm Operations for the Month of January, Wheat",
      "https://pau.edu/content/extserv/fo/1.pdf"), "High (January and April operations read directly from the PAU PDFs supplied in Content/)",
     "Punjab, India"),
    (262, "Manganese deficiency -- how to recognise and treat it",
     "Manganese deficiency may appear in coarse textured soils where wheat follows paddy. The middle leaves show "
     "interveinal chlorosis with light grayish yellow to pinkish brown coloured spots or streaks. If such symptoms "
     "are noticed, spray the crop with 0.5 per cent manganese sulphate solution (1 kg manganese sulphate in 200 "
     "litres of water per acre), giving two to three sprays at weekly interval on sunny days. Note this is a "
     "NUTRIENT disorder, not a disease -- the yellowing can be mistaken for early rust, but there are no pustules "
     "and no yellow powder rubs off.",
     ("Punjab Agricultural University — Farm Operations for the Month of January, Wheat",
      "https://pau.edu/content/extserv/fo/1.pdf"), "High (symptoms and treatment read directly from the PAU January PDF supplied in Content/). The "
     "rust-confusion caveat is composed from the diagnosis rows in this corpus.", "Punjab, India"),
    (263, "Sulphur deficiency -- how to recognise and treat it",
     "Sulphur deficiency may appear in wheat grown on sandy soils, especially during prolonged winter rains. In this "
     "deficiency the YOUNGER leaves turn yellow leaving the tip slightly green. If such symptoms are noticed, "
     "broadcast gypsum at 100 kg per acre. The younger-leaf pattern distinguishes it from manganese deficiency, "
     "which shows on middle leaves.",
     ("Punjab Agricultural University — Farm Operations for the Month of January, Wheat",
      "https://pau.edu/content/extserv/fo/1.pdf"), "High (read directly from the PAU January PDF supplied in Content/)", "Punjab, India"),
    (264, "Aphids -- economic threshold and treatment",
     "Observe the fields for appearance of aphids. If the population reaches the economic threshold level of 5 "
     "aphids per earhead, give two sprays of 2 litres PAU Homemade neem extract at weekly interval, or a single "
     "spray of 20 g Actara/Taiyo 25 WG (thiamethoxam) in 80-100 litres of water per acre. Note the water volume "
     "here is 80-100 litres per acre, NOT the 200 litres used for rust sprays.",
     ("Punjab Agricultural University — Farm Operations for the Month of February, Wheat",
      "https://pau.edu/content/extserv/fo/2.pdf"), "High (read directly from the PAU February PDF supplied in Content/). Included because aphids are the "
     "other thing a farmer finds when scouting for rust at the same growth stage.", "Punjab, India"),
    (265, "Flag smut -- rogue and burn",
     "Wheat plants affected with flag smut should be rogued out and burnt. Special attention should be given in "
     "Ropar and Hoshiarpur areas. This is a sanitation measure, not a spray decision, and is done in February.",
     ("Punjab Agricultural University — Farm Operations for the Month of February, Wheat",
      "https://pau.edu/content/extserv/fo/2.pdf"), "High (read directly from the PAU February PDF supplied in Content/)", "Punjab, India"),
    (266, "Very late sowing -- the January cut-off",
     "Wheat variety PBW 757 can be sown under irrigated very late sown conditions up to 15 January. This is the "
     "latest sowing option in the PAU calendar; PBW 757 matures in about 114 days, is resistant to yellow and brown "
     "rust, and yields about 15.8 quintals per acre -- markedly lower than a timely sown crop, which is the cost of "
     "sowing that late.",
     ("Punjab Agricultural University — Farm Operations for the Month of January, Wheat",
      "https://pau.edu/content/extserv/fo/1.pdf"), "High (the January cut-off read directly from the PAU PDF supplied in Content/; the PBW 757 "
     "characteristics from the Package of Practices variety table).", "Punjab, India"),
    (240, "Basal fertiliser at sowing -- irrigated wheat",
     "Drill 55 kg DAP or 155 kg single super phosphate (SSP) at the time of sowing in medium fertility soil. No urea "
     "is required at sowing if DAP is used as the source of phosphorus; however, apply 20 kg urea per acre at sowing "
     "if phosphorus is applied through SSP. Apply muriate of potash at 20 kg per acre in soils testing low in "
     "available potash, but in the districts of Shaheed Bhagat Singh Nagar, Gurdaspur, Hoshiarpur, Mohali and Ropar "
     "apply 40 kg muriate of potash per acre. Drill 65 kg DAP in Happy Seeder or Super Seeder sown wheat at sowing.",
     ("Punjab Agricultural University — Farm Operations for the Month of November, Wheat",
      "https://pau.edu/content/extserv/fo/11.pdf"), "High (read directly from the PAU PDF you supplied; extracted with pypdf)", "Punjab, India"),
    (241, "Nitrogen top-dressing and the Leaf Colour Chart",
     "For need-based nitrogen application in wheat using the PAU Leaf Colour Chart (LCC), drill 55 kg DAP per acre at "
     "sowing to medium fertility soils, then apply 40 kg urea per acre to timely sown wheat and 25 kg urea per acre "
     "to late sown wheat (sown after 15 December) with the first irrigation. Note the link to disease: higher "
     "nitrogen is associated with increased stripe rust severity, so nitrogen should be matched to need rather than "
     "applied heavily by default.",
     ("Punjab Agricultural University — Farm Operations for the Month of November, Wheat",
      "https://pau.edu/content/extserv/fo/11.pdf"), "High (fertiliser figures read directly from the PAU PDF you supplied). The nitrogen-rust link is from "
     "the verified nitrogen rows elsewhere in this corpus.", "Punjab, India"),
    (242, "Fertiliser for rainfed (barani) wheat",
     "For rainfed wheat, at the time of sowing apply 35 kg urea, 100 kg single super phosphate and 20 kg muriate of "
     "potash per acre in medium to high moisture storage capacity soil (sandy loam and finer soils). In loamy sand "
     "soil (low moisture storage capacity), the fertilizer dose should be reduced to half. Apply potassium only to "
     "soils testing low in this nutrient.",
     ("Punjab Agricultural University — Farm Operations for the Month of November, Wheat",
      "https://pau.edu/content/extserv/fo/11.pdf"), "High (verbatim from the PAU PDF you supplied)", "Punjab, India (rainfed)"),
    (243, "Micronutrients -- zinc, sulphur and manganese",
     "Zinc: if zinc sulphate was not applied to the previous rice or maize crop, apply 25 kg zinc sulphate (21%) or "
     "16 kg zinc sulphate (33%) per acre at sowing in zinc deficient soils. Sulphur: apply 100 kg gypsum per acre at "
     "sowing in sandy soils; if wheat follows groundnut which received the recommended dose of gypsum, apply 50 kg "
     "gypsum per acre. Manganese: if manganese deficiency was noticed last year, avoid sowing durum varieties in "
     "those fields; in manganese deficient soils give one spray of 0.5% manganese sulphate (1 kg manganese sulphate "
     "in 200 litres of water) 2-4 days before first irrigation and three sprays afterwards at weekly intervals.",
     ("Punjab Agricultural University — Farm Operations for the Month of November, Wheat",
      "https://pau.edu/content/extserv/fo/11.pdf"), "High (read directly from the PAU PDF you supplied)", "Punjab, India"),
    (244, "Weed control -- Phalaris minor and wild oats",
     "Pre-emergence, within 2 days of sowing using 200 litres of water per acre, apply any ONE of: Stomp 30 EC "
     "(pendimethalin) at 1.5 litre/acre, Awkira/Momiji 85 WG (pyroxasulfone) at 60 g/acre, Platform 385 SE "
     "(pendimethalin + metribuzin) at 1.0 litre, or Daksh Plus 48 EC. Alternatively, Phalaris minor and wild oats "
     "can be controlled with isoproturon sprayed 2-3 days before first irrigation using 150 litres of water: "
     "isoproturon 75 WP at 500 g/acre on heavy textured soil, 400 g/acre on medium textured soils, and 300 g/acre "
     "on light textured soils. Where there is a problem of isoproturon resistance, do not use this herbicide.",
     ("Punjab Agricultural University — Farm Operations for the Month of November, Wheat",
      "https://pau.edu/content/extserv/fo/11.pdf"), "High (read directly from the PAU PDF you supplied). Note the water volume differs by operation -- 200 "
     "litres/acre pre-emergence, 150 litres/acre for isoproturon -- so spray volume is not one fixed number.",
     "Punjab, India"),
    (245, "Weed control -- mixed grass and broadleaf infestation",
     "Sulfosulfuron at 13 g/acre can be sprayed before irrigation using 150 litres of water; do not use sulfosulfuron "
     "if any broad leaf crop is sown in the wheat, or where jowar or maize is to be sown after wheat. For mixed "
     "infestation of grasses and broadleaf weeds, 2,4-D at 250 g/acre or metsulfuron at 10 g/acre can be tank mixed "
     "with clodinafop 15 WP at 160 g/acre or fenoxaprop-p-ethyl 10 EC at 400 ml/acre.",
     ("Punjab Agricultural University — Farm Operations for the Month of November, Wheat",
      "https://pau.edu/content/extserv/fo/11.pdf"), "High (read directly from the PAU PDF you supplied)", "Punjab, India"),
    (246, "November sowing checklist and rainfed/durum variety choice",
     "Sowing of timely sown wheat varieties (PBW 872, PBW 826, PBW 803, PBW 824, Sunehri PBW 766, PBW 1 Chapati, "
     "DBW 222, DBW 187, HD 3226, Unnat PBW 343, Unnat PBW 550, PBW Zn 2, PBW RS 1, PBW 1 Zn, PBW 725, PBW 677, "
     "HD 3086) should be completed up to the fourth week of November. PBW 869 is recommended for sowing with Happy "
     "Seeder/Super Seeder in in-situ rice residue managed fields. After the fourth week of November prefer PBW 771 "
     "and PBW 752. Under RAINFED conditions grow PBW 660. Durum varieties WHD 943 and PDW 291 can be grown under "
     "irrigated conditions from the last week of October to the first week of November -- but do not grow durum "
     "wheat in light soils.",
     ("Punjab Agricultural University — Farm Operations for the Month of November, Wheat",
      "https://pau.edu/content/extserv/fo/11.pdf"), "High (read directly from the PAU PDF you supplied). PBW 660 for rainfed conditions does not appear in "
     "the Package of Practices variety table extracted into variety_agronomy_table.csv.", "Punjab, India"),
]

CORPUS["pakistan_agronomy"] = [
    (270, "Pakistan: optimum wheat sowing date and the cost of delay",
     "Sowing date trials at the Wheat Research Institute, AARI Faisalabad tested seven sowing dates at 10-day "
     "intervals from 1 November. In all sowing date trials, the 1 November planting date proved most appropriate for "
     "obtaining maximum grain yield. The cost of delay in Pakistan is steep: yield falls by around 1.3% per day for "
     "each day sowing is postponed, because summers are expanding and winters shrinking, narrowing the wheat "
     "planting window.",
     ("Ahmad et al. 2023, SABRAO J. Breed. Genet. 55(3):749-759 — MH-21, a novel high-yielding and rusts "
      "resistant bread wheat variety for irrigated areas of Punjab, Pakistan (Wheat Research Institute, AARI, "
      "Faisalabad)",
      "https://sabraojournal.org/wp-content/uploads/2023/06/SABRAO-J-Breed-Genet-55-3-749-759-MS22-168.pdf"),
     "High (fetched first-hand; peer-reviewed paper from AARI Faisalabad, the Pakistani institute that actually "
     "releases these varieties). The 1.3%-per-day figure is the PAKISTAN equivalent of PAU's 150 kg/acre-per-week "
     "penalty -- prefer this one for Pakistan.", "Irrigated Punjab, Pakistan"),
    (271, "Pakistan: seed rate and fertiliser dose from AARI trials",
     "Among four tested seed rates (75, 100, 125 and 150 kg/ha), 100 kg/ha proved best. Among four tested fertiliser "
     "doses (0-0-0, 120-90-60, 120-114-60 and 160-171-60 N-P-K kg/ha), the third dose -- 120-114-60 -- proved most "
     "suitable for maximum yield. Trials ran for three consecutive years (2014-2017) at WRI, Faisalabad.",
     ("Ahmad et al. 2023, SABRAO J. Breed. Genet. 55(3):749-759 — MH-21, a novel high-yielding and rusts "
      "resistant bread wheat variety for irrigated areas of Punjab, Pakistan (Wheat Research Institute, AARI, "
      "Faisalabad)",
      "https://sabraojournal.org/wp-content/uploads/2023/06/SABRAO-J-Breed-Genet-55-3-749-759-MS22-168.pdf"),
     "High (fetched first-hand). These are PAKISTANI trial figures and should be preferred over the Indian Punjab "
     "seed rate (40 kg/acre) and fertiliser schedule for a Pakistani user. Note 100 kg/ha here matches the seed rate "
     "independently reported for BARS-09 in rainfed Punjab.", "Irrigated Punjab, Pakistan"),
    (272, "Pakistan: MH-21, a current rust-resistant released variety",
     "MH-21 (advanced line V-12304) was approved by the Punjab Seed Council in 2021 for general cultivation in "
     "irrigated areas of Punjab, Pakistan, selected for better grain yield, nutritional quality and resistance "
     "against rusts. It was developed by the Wheat Research Institute, AARI, Faisalabad. In National Uniform Wheat "
     "Yield Trials across 18 locations it out-yielded the check Faisalabad-08 by 8.80% (2014-15), 1.16% (2017-18) "
     "and 9.91% (2019-20), and also beat checks Ghazi-19 and Pak-13. In provincial trials at 21 locations it gave "
     "4.4% more yield than Faisalabad-08 in normal planting and 7.1% more in late planting.",
     ("Ahmad et al. 2023, SABRAO J. Breed. Genet. 55(3):749-759 — MH-21, a novel high-yielding and rusts "
      "resistant bread wheat variety for irrigated areas of Punjab, Pakistan (Wheat Research Institute, AARI, "
      "Faisalabad)",
      "https://sabraojournal.org/wp-content/uploads/2023/06/SABRAO-J-Breed-Genet-55-3-749-759-MS22-168.pdf"),
     "High (fetched first-hand). This is a PAKISTAN-RELEASED variety a farmer can actually plant, unlike the Indian "
     "PBW/DBW/HD varieties elsewhere in this corpus.", "Irrigated Punjab, Pakistan"),
    (273, "Pakistan: rust screening is done on the modified Cobb's scale by CDRI/NARC",
     "Disease screening of Pakistani wheat lines against leaf and yellow rusts uses the modified Cobb's scale "
     "(Peterson et al., 1948), carried out by the Crop Disease Research Institute (CDRI), NARC, Islamabad. This is "
     "the same severity scale documented elsewhere in this corpus, and CDRI/NARC is the body whose ratings underlie "
     "Pakistani variety recommendations -- alongside the Relative Resistance Index (RRI) reported for varieties such "
     "as BARS-09.",
     ("Ahmad et al. 2023, SABRAO J. Breed. Genet. 55(3):749-759 — MH-21, a novel high-yielding and rusts "
      "resistant bread wheat variety for irrigated areas of Punjab, Pakistan (Wheat Research Institute, AARI, "
      "Faisalabad)",
      "https://sabraojournal.org/wp-content/uploads/2023/06/SABRAO-J-Breed-Genet-55-3-749-759-MS22-168.pdf"), "High (fetched first-hand). Confirms that the Cobb's scale rows in this corpus are the correct scale for "
     "interpreting Pakistani variety data.", "Pakistan"),
    (275, "Pakistan: Akbar-2019 -- the dominant irrigated Punjab variety",
     "Akbar-2019 was approved in 2019 and developed by the Wheat Research Institute, Ayub Agricultural Research "
     "Institute (AARI), Faisalabad, for irrigated areas of Punjab, Pakistan. Rust resistance index (RRI) is 7.42 "
     "against yellow rust and 8.97 against leaf rust -- both above the desirable threshold of 7. It matures in "
     "140-145 days, is medium tall (115-120 cm), semi-erect with a tapering head and whitish straw colour, and has "
     "good tillering capacity (380-430 tillers/m2). Grain quality: 1000-kernel weight 40-42 g, protein 12.5-14.9%, "
     "starch 53.7-55.8%, gluten 25.0-30.0%. It out-yielded checks Faisalabad-08 by 1.44% and Galaxy-13 by 4.28% in "
     "provincial trials (2015-16), and Faisalabad-08 by 7.05% (2016-17) and 1.40% (2017-18) nationally.",
     ("Journal of Agricultural Research — AKBAR-2019: a new high yielding and rust resistant bread wheat variety "
      "for irrigated areas of Punjab, Pakistan (Wheat Research Institute, AARI Faisalabad)",
      "http://jaragri.com/jar/index.php/jar/article/view/263"),
     "High (fetched first-hand). PAKISTAN-NATIVE and the highest-value variety row in this corpus -- Akbar-2019 is "
     "reported to cover a very large share of Pakistan's wheat area. Its RRI of 7.42 for yellow rust is directly "
     "comparable with BARS-09's, using the same index documented elsewhere in this corpus. The source lists test "
     "weight as '71.4-76.4 kg/ha', which is almost certainly kg/hl (hectolitre weight) mis-stated in the original; "
     "it is omitted here rather than reproduced.", "Irrigated Punjab, Pakistan"),
    (276, "Pakistan: Dilkash-20 -- durable adult-plant rust resistance",
     "Dilkash-20 was developed by the Wheat Research Institute (WRI), Faisalabad, and approved by the Punjab Seed "
     "Council for general cultivation. It is medium height (105-115 cm), semi-erect, produces about 425 tillers per "
     "m2, takes 119 days to heading and 145-150 days to maturity. It possesses effectual, durable resistance against "
     "brown and yellow rusts based on ADULT PLANT RESISTANCE genes -- the durable kind rather than short-lived "
     "all-stage resistance. It out-yielded Faisalabad-08 and Punjab-11 by 10.86% and 10.40% in station trials, a "
     "check by 4.06% provincially, and checks by 17.40% and 12.03% in national trials (2018-19 and 2019-20).",
     ("SABRAO J. Breed. Genet. — DILKASH-20: a newly approved wheat variety recommended for Punjab, Pakistan, "
      "with supreme yielding potential and disease resistance (Wheat Research Institute, Faisalabad)",
      "https://sabraojournal.org/dilkash-20-newly-approved-wheat-variety-recommended-punjab-pakistan-supreme-yielding-potential-disease-resistance/"),
     "High (fetched first-hand). PAKISTAN-NATIVE. Note the variety is named Dilkash-20 but the source gives Punjab "
     "Seed Council approval as 2023 -- likely the candidate-line year versus the approval year; both are recorded "
     "rather than reconciled. No numeric RRI is given in the source.", "Punjab, Pakistan"),
    (277, "Pakistan: the check varieties, and what they signal",
     "Pakistani national and provincial wheat yield trials measure new candidates against a standing set of check "
     "varieties: Faisalabad-08 (the most frequently used), Galaxy-13, Punjab-11, Ghazi-19 and Pak-13. A variety "
     "being used as a check means it is the incumbent being replaced, not that it is currently recommended. "
     "Faisalabad-08 in particular appears as the check in the Akbar-2019, Dilkash-20 and MH-21 release papers alike, "
     "and separate field studies record it under heavy yellow rust pressure -- so a farmer still growing "
     "Faisalabad-08 should treat replacement as the live question.",
     ("Composed from the Akbar-2019, Dilkash-20 and MH-21 release papers, all read first-hand", ""),
     "High as a synthesis; each underlying variety row is independently verified. Useful because it converts a list "
     "of trial checks into an actionable signal about which varieties are ageing out.", "Punjab, Pakistan"),
    (274, "Pakistan: current released varieties and the Faisalabad-08 benchmark",
     "The Wheat Research Institute, AARI Faisalabad has released varieties including Anaj-17, Akbar-19, Dilkash-20, "
     "Subhani-21, MH-21 and Arooj-2022. Faisalabad-08 remains the standard CHECK variety in Pakistani national and "
     "provincial yield trials, alongside Ghazi-19 and Pak-13 -- which is a useful signal in itself: newer releases "
     "are measured against it precisely because it is the incumbent being replaced.",
     ("Ahmad et al. 2023, SABRAO J. Breed. Genet. 55(3):749-759 — MH-21, a novel high-yielding and rusts "
      "resistant bread wheat variety for irrigated areas of Punjab, Pakistan (Wheat Research Institute, AARI, "
      "Faisalabad)",
      "https://sabraojournal.org/wp-content/uploads/2023/06/SABRAO-J-Breed-Genet-55-3-749-759-MS22-168.pdf"),
     "Medium. The variety list is from search results describing AARI's releases; only MH-21, Faisalabad-08, "
     "Ghazi-19 and Pak-13 are confirmed first-hand from the fetched paper. Per-variety rust ratings and agronomy for "
     "Akbar-19, Dilkash-20, Subhani-21 and Arooj-2022 are NOT yet established -- see the sourcing note.",
     "Punjab, Pakistan"),
    (280, "Pakistan, official: Punjab pest alert for wheat rust (February 2026)",
     "The Punjab Agriculture Department's Directorate General of Pest Warning and Quality Control of Pesticides "
     "issued a pest alert for wheat rust on 11 February 2026 (No. 915-26). Yellow (stripe) rust thrives at 10-20 C "
     "and brown (leaf) rust at 20-25 C, with high humidity; both were found in D.G. Khan, Bahawalpur and Sahiwal "
     "divisions in the first week of February 2026. Infected spots and patches must be treated immediately with the "
     "recommended fungicides, keeping the pre-harvest interval in view: propiconazole 25% EC 200 ml per acre (PHI 30 "
     "days); triadimefon 25% WP 100 g per acre (PHI 15-20 days); azoxystrobin + difenoconazole 325 SC 200 ml per "
     "acre (PHI 28 days).",
     ("Punjab Agriculture Department, DG Pest Warning & Quality Control of Pesticides: Pest alert for wheat rust, "
      "No. 915-26, 11 Feb 2026",
      "docs/sources/punjab/Punjab_PWQCP_Pest_Alert_Wheat_Rust_2026-02-11.jpeg"),
     "High (official Punjab government letter, read first-hand from the signed copy).", "Punjab, Pakistan"),
    (281, "Pakistan, official: Punjab Agriculture Extension advice for wheat rust (16-28 February 2026)",
     "The Punjab Agriculture Department's fortnightly recommendations (Zarai Sifarishat, 16-28 February 2026, DG "
     "Agriculture Extension) say two rusts attack wheat in Punjab: yellow rust, with small yellow spots in straight "
     "lines (stripes), and brown leaf rust, with brown spots scattered without order. Their spores spread by air and "
     "attack varieties without resistance; winter rain helps them spread. Yellowing of leaves alone is not a sign of "
     "rust. Control: do not use more nitrogen fertiliser than recommended; use potash fertiliser to strengthen the "
     "crop; in a severe attack, on the Agriculture Department's advice, spray one of these fungicides: propiconazole "
     "25% EC 200 ml per acre (PHI 30 days); triadimefon 25% WP 100 g (PHI 15-20 days); azoxystrobin + "
     "difenoconazole 325 SC 200 ml (PHI 28 days); tebuconazole + trifloxystrobin 75% WG 65 g (PHI 30-40 days).",
     ("Punjab Agriculture Department, DG Agriculture (Extension): Zarai Sifarishat 16-28 Feb 2026, wheat, p. 20 (Urdu)",
      "docs/sources/punjab/Punjab_Agri_Recomm_2026-02-16_to_28_wheat_page.jpg"),
     "High (official Punjab government recommendations, read first-hand and translated from Urdu by the team).",
     "Punjab, Pakistan"),
]

CORPUS["monitoring_forecasting"] = [
    (163, "How regional forecasting works",
     "Regional stripe rust forecasting uses autumn and winter weather data to predict epidemic severity ahead of the "
     "growing season, so that variety choice and fungicide budgeting can be decided before the crop is at risk. The "
     "Washington State University programme, run with USDA-ARS plant pathologist Dr Xianming Chen, issues an initial "
     "forecast from November-December weather data and a follow-up forecast in early March based on full winter "
     "(November-February) data.",
     WSU_26, "High (methodology confirmed verbatim)", "US Pacific Northwest (model for other regions)"),
    (144, "Worked example of a seasonal forecast output",
     "As a concrete example of what a forecast produces: using models based on November and December 2025 weather "
     "data, WSU predicted that stripe rust in the 2026 wheat growing season may be a severe epidemic, with anywhere "
     "from 0 to 40% yield loss in commercially grown varieties and 35.3-78.2% (average 56.7%) in susceptible "
     "varieties. Note that forecasts break results down by variety resistance rating, not by sub-region, and that any "
     "specific season's numbers go stale -- this is included to show the shape of a forecast, not as current advice.",
     WSU_26, "High (verbatim; corrects the '40-60% for eastern PNW' figure in rag_v3_cited, which does not appear in the source)", "US Pacific Northwest, 2026 season"),
    (61, "How accurate weather-threshold forecasting is",
     "For the threshold-based stripe rust weather model, probabilities of detection were at or above 0.90 and false "
     "alarm ratios were at or below 0.38 on average, with critical success indexes ranging from 0.63 to 1. Weather-"
     "based infection prediction is therefore reliable enough to drive scouting priorities.",
     THRESH, "High (verbatim from PubMed abstract; journal page paywalled)", "Global"),
    (62, "Early warning systems for smallholder farmers",
     "An early warning system to predict and mitigate wheat rust diseases in Ethiopia was published as open-access "
     "work in Environmental Research Letters (Allen-Sader et al. 2019, 14:115004). It is the working model for how "
     "rust surveillance can reach smallholder farmers directly in a low-infrastructure setting, combining "
     "environmental monitoring, field and mobile-phone surveillance, spore dispersal and disease suitability "
     "forecasting, and onward communication to advisors and farmers.",
     ("Allen-Sader et al. 2019, Environ. Res. Lett. 14:115004 — An early warning system to predict and mitigate "
      "wheat rust diseases in Ethiopia",
      "https://iopscience.iop.org/article/10.1088/1748-9326/ab4034"),
     "Medium. Title, authors, journal and open-access status are confirmed from the PDF you supplied; the component "
     "description is a faithful summary rather than a verbatim quote, because the body text did not extract cleanly. "
     "Re-extract before relying on the component list.", "Ethiopia / East Africa"),
    (126, "Why scouting intervals must be short",
     "Once infection occurs, the fungus may produce new generations of urediniospores in as few as 10 days under "
     "optimal environmental conditions, and WSU advises early-spring scouting as a core management practice. Because "
     "a generation can turn over inside 10 days, inspection intervals longer than about a week can miss the decision "
     "window entirely -- by the time damage is obvious the protective spray timing has usually passed.",
     CPN, "High (the 10-day generation time is quoted verbatim from Crop Protection Network and the scouting "
     "practice from WSU, both fetched first-hand. Replaces an UNSOURCED placeholder; the per-hectare scouting cost "
     "invented in rag_v1/v2 remains removed.)", "Global"),
]

CORPUS["economics_decisions"] = [
    (51, "Economic threshold for a spray decision",
     "A commonly cited economic threshold for stripe rust is 1-5% of plants showing symptoms or leaf area infected. "
     "Washington State University states the threshold slightly differently, as 2-5% rust on a susceptible variety. "
     "These are separate extension recommendations from different regions rather than one agreed number, and both are "
     "derived from North American conditions -- local grain prices and input costs shift the true break-even point.",
     ALBERTA, "High (verbatim); regional applicability flagged", "North America (verify locally before applying elsewhere)"),
    (52, "Yield benefit from fungicide varies enormously",
     "Within the same environment, yield improvement provided by fungicides can range between 5.5% and 44.0%. There is "
     "no single reliable 'fungicide gives you X percent' figure -- the benefit depends on disease pressure, variety "
     "susceptibility and application timing, which is why a threshold-based decision beats spraying by routine.",
     ALBERTA, "High (verbatim; the '10-15% under moderate-to-high pressure' figure in the draft was not supported by the source and was removed)", "North America"),
    (159, "Global annual loss from stripe rust",
     "Annual global wheat yield losses caused by Puccinia striiformis amount to nearly 5.47 million tonnes, equivalent "
     "to USD 979 million per year.",
     PLANTS26, "High (verbatim quote confirmed in this source)", "Global"),
    (55, "Global annual loss from all three wheat rusts",
     "Global losses from all three rusts average at least 15.04 million tons (552.8 million bushels) per year, "
     "equivalent to an average annual loss of about USD 2.9 billion a year.",
     CIMMYT_RUST, "High (verbatim, full article fetched)", "Global"),
    (57, "How much of the world's wheat is exposed",
     "Globally, only 3.2 percent of the wheat crop is grown in areas not susceptible to rust infection, while 62.7 "
     "percent of the crop is in areas vulnerable to all three rusts.",
     CIMMYT_RUST, "High (verbatim, full article fetched)", "Global"),
    (161, "How bad a local epidemic can get",
     "Localized epidemics frequently cause yield losses exceeding 50% in susceptible cultivars and, under highly "
     "favourable conditions, reaching up to 64-100%. Average global figures badly understate what a single bad season "
     "does to one susceptible field.",
     PLANTS26, "High (verbatim quote confirmed)", "Global"),
    (162, "Regional loss examples",
     "Between 2000 and 2007 stripe rust was reported annually in more than 15 U.S. states and resulted in estimated "
     "yield losses exceeding 6.5 million tonnes. In China, a severe outbreak in 2002 affected over 6.6 million "
     "hectares across 11 provinces, with up to 13.8 million tonnes of yield loss reported.",
     PLANTS26, "High (verbatim; corrects substantially understated figures in rag_v3_cited)", "United States, China"),
    (168, "The cost of responding with chemicals alone",
     "During the 2010 stripe rust epidemic in Ethiopia the government spent more than USD 3.2 million just to buy "
     "fungicides. This is the counterfactual case for investing in resistant varieties: chemical response to an "
     "epidemic already underway is expensive and recurring, whereas resistance is carried in the seed.",
     CIMMYT_ETH, "High (verbatim, full article fetched)", "Ethiopia"),
]

# ---------------------------------------------------------------------------
# Rejected candidates, with reasons.
# ---------------------------------------------------------------------------

REJECTED = [
    (50, "v4_new", "Drone/aerial spray coverage", "Out of scope",
     "Verified, but general spray-technology guidance rather than stripe rust knowledge; adds retrieval noise for a farmer-facing rust assistant."),
    (53, "v4_new", "Break-even spray formula", "Unverifiable + wrong currency context",
     "Source URL redirects to an index page; search surfaced a different K-State example with conflicting figures ($4/bu, $30/acre, 7.5 bu/acre vs the row's $12/bu, $28/acre, 3.3 bu/acre). US-dollar worked example is not usable for the target region anyway."),
    (54, "v4_new", "Stripe-rust-only global loss, cited to CIMMYT", "Citation does not support the claim",
     "The CIMMYT article gives only a combined three-rust figure. The 5.47 Mt / $979M numbers do not appear there. Those figures ARE verbatim-confirmed in PMC13074340, so the fact is kept via candidate 159 with the correct citation."),
    (56, "v4_new", "Recommended global R&D investment ($108M/yr)", "Out of scope",
     "Verified, but research-funding policy is not something a farmer-facing assistant should retrieve on."),
    (58, "v4_new", "China 2017 loss of 1.5 billion kg", "Unverifiable",
     "APS journal returned 403. The same paper's actual figures, recovered separately (candidate 160), differ from what was attributed to it, so nothing from this citation is trusted."),
    (65, "v4_new", "Bacillus subtilis E1R-j", "Unverifiable",
     "Paywalled, no abstract accessible. Biocontrol is already covered by the fully-verified Pakistani endophyte study (candidates 66-68) and a general B. subtilis entry."),
    (69, "v4_new", "Serenade ASO / QST 713 commercial product", "Unverifiable + names a commercial product",
     "MDPI page returned 403 and search results conflated several different papers. Naming a specific commercial product on an unverified efficacy claim is the highest-risk kind of row in this corpus."),
    (70, "v4_new", "AMF + Trichoderma combination", "Unverifiable",
     "Same inaccessible meta-analysis as candidate 69; no reliable snippet attributable to this paper."),
    (74, "v4_new", "Six varieties resistant to multiple pathotypes", "Unsourced variety-resistance claim",
     "The staging sheet itself flags that this list may come from a different paper than the one cited, and searches did not corroborate it. This is exactly the failure mode that made v1/v2's variety data unreliable."),
    (76, "v4_new", "Ug99 background", "Wrong pathogen + citation does not support claim",
     "Stem rust, not stripe rust. The cited CIMMYT page contains none of the specific claims (Sr31, >90% susceptibility, spread to Yemen/Iran)."),
    (77, "v4_new", "Kenya Ug99 fungicide trial", "Wrong pathogen",
     "Stem rust trial. Tebuconazole is relevant to stripe rust, but this trial's results are not stripe rust evidence and would be misleading if retrieved as such."),
    (78, "v4_new", "Integrated management principle from stem rust literature", "Redundant + wrong-pathogen sourcing",
     "The IPM principle is retained as a general entry (candidate 120) without borrowing a stem rust citation for it."),
    (164, "v4_new", "Kenya: Robin (KALRO)", "Weak source",
     "A farming blog that could not be fetched, making a variety resistance claim. Below the evidentiary bar applied to every other variety row here."),
    (165, "v4_new", "Kenya: Njoro 2 (KALRO)", "Weak source + wrong pathogen",
     "Same blog source, and the claim is stem rust resistance."),
    (170, "v4_new", "India: DBW 222 (Karan Narendra)", "Citation does not support the claim",
     "The source states resistance to BROWN rust only and never mentions stripe rust, Karnal bunt or loose smut. The stripe rust claim -- the only reason to include the row -- is unsupported."),
    (171, "v4_new", "China: Yr-gene pyramiding combinations", "Strong citation mismatch",
     "The cited paper covers 82 Xinjiang cultivars and different genes entirely (Yr29, Yr39, Yr46, Yr69, YrTr1). The row's Sichuan Chuanyu-series claims and specific gene pairings appear nowhere in it. The general gene-stacking principle is retained via candidates 143/147/121."),
    (141, "v3_cited", "PstS2 virulence gene list", "Likely wrong gene list",
     "Claims virulence to Yr2/6/7/8/9/25; independent snippets of the same paper instead report Yr1, Yr17, Yr32. Cannot be resolved without the paywalled full text."),
    (146, "v3_cited", "CIMMYT '1-2 seedling + 2-3 APR genes'", "Specific figure unverifiable",
     "Source is real but paywalled; the precise gene counts could not be confirmed. The durable-stacking principle is retained without the invented precision."),
    (154, "v3_cited", "Protection duration by number of modes of action", "Unsourced numbers",
     "The cited WSU URL is a file-listing page with no prose. The '3 weeks, plus 7-10 days' figures have no traceable origin."),
    (155, "v3_cited", "Winter wheat prophylactic application guidance", "Unsourced + superseded",
     "Same file-listing page. Superseded by candidate 156, which is a verbatim WSU decision rule."),
    (160, "v3_cited", "Global percentage yield loss estimates", "Citation mismatch",
     "The cited paper is a China-specific cultivar trial, not a global estimate study, and its real figures (32% two-year mean; 21.5-69.9% for susceptible cultivars) differ from the claimed global 18-21.5% / regional 10.1-28.1%. Those real figures were only recoverable from secondary sources, so nothing is carried forward."),
    (82, "v1_v2_variety", "WB-Grainfield", "No gene data + internal tension",
     "Release year unconfirmed, no gene IDs found, and the published leaf rust rating (7/9, fairly susceptible) conflicts with the claimed Lr26."),
    (83, "v1_v2_variety", "Everest", "Institution and year both wrong, no gene data",
     "Kansas State 2009, not Colorado State 2012. With the gene claims unsupported too, nothing usable remains."),
    (85, "v1_v2_variety", "Faller", "No rust gene data",
     "Institution and year confirmed, but Faller is documented for Fhb1 Fusarium head blight resistance, not the claimed rust genes. Nothing to assert either way."),
    (86, "v1_v2_variety", "Prosper", "Wrong year, no gene data",
     "Released 2011, not 2014; only qualitative disease-resistance language documented."),
    (87, "v1_v2_variety", "SY Soren", "No gene data",
     "Only vendor disease ratings found, no gene IDs to confirm or deny."),
    (88, "v1_v2_variety", "WB9507", "Contradicted",
     "Extension sources say growers should be vigilant about spraying for stripe rust on WB9507 and that it lacks strong stripe rust resistance, directly contradicting the claimed Yr5. Not retained even as a susceptible check, being a US spring wheat of no relevance to the target region."),
    (89, "v1_v2_variety", "Desert King", "Institution and year both wrong",
     "CIMMYT/INIA germplasm released via UC Davis around 2005, not Arizona Crop Improvement 2010. Gene claims unsupported."),
    (91, "v1_v2_variety", "Brigade", "Institution unverified",
     "A real durum named Brigade exists but appears to be an AAFC release, not NDSU. No registration found to settle it."),
    (92, "v1_v2_variety", "Divide", "No gene data",
     "Institution and year check out, but no Lr/Yr/Sr genes are documented for Divide itself."),
    (93, "v1_v2_variety", "Alkabo", "Contradicted + wrong year",
     "Released 2005, not 2012, and a rust race isolated from Alkabo was virulent against the very gene (Lr14a) the row claims protects it."),
    (96, "v1_v2_variety", "Seri 82", "Unresolved gene conflict",
     "One source attributes Yr2/Yr7/Yr9; the claimed Lr34/Lr13 could be neither confirmed nor denied."),
    (98, "v1_v2_variety", "Kiran", "Variety not confirmed to exist as described",
     "No AARI 'Kiran' release in 1991 could be found, only a 'Kiran-95' in a different context, and no gene data at all."),
    (112, "v1_v2_fungicide", "Mancozeb + Metalaxyl for stripe rust", "Chemistry wrong",
     "Metalaxyl is a phenylamide targeting oomycetes (late blight, downy mildews), a different kingdom from Puccinia. Real product, wrong disease -- recommending it for stripe rust would waste a farmer's money."),
    (115, "v1_v2_fungicide", "stem_rust: propiconazole + cyproconazole", "Out of scope (stem rust)",
     "The actives are covered by the stripe rust entries; the stem-rust framing and its unsourced numbers are not carried over."),
    (116, "v1_v2_fungicide", "stem_rust: epoxiconazole", "Out of scope (stem rust)",
     "Epoxiconazole is retained within the pyraclostrobin pre-mix entry; the standalone stem rust row is not."),
    (117, "v1_v2_fungicide", "stem_rust: trifloxystrobin + propiconazole", "Out of scope (stem rust)",
     "The trifloxystrobin + tebuconazole pre-mix is retained via the sourced Punjab advisory instead."),
    (118, "v1_v2_fungicide", "stem_rust: bixafen + prothioconazole (Ug99)", "Out of scope + internally contradictory",
     "Lists Sr31 as a resistance gene in a row whose own note calls for Sr31-independent deployment, Sr31 being the gene Ug99 is famous for defeating."),
    (119, "v1_v2_fungicide", "stem_rust: tebuconazole + azoxystrobin", "Out of scope (stem rust)",
     "Both actives are already covered in the stripe rust entries."),
    (103, "v1_v2_variety", "India/CIMMYT: Sonalika", "Source gives no rust data at all",
     "The CIMMYT article was fetched first-hand and confirms Sonalika as a Green Revolution semi-dwarf, 'the most "
     "widely grown variety during this period', very early maturing, and 'still grown in India today'. But it says "
     "nothing whatsoever about rust resistance or susceptibility. The row existed only to serve as a susceptible "
     "reference variety, and that is precisely the claim the source does not support. Worth re-adding if a source "
     "with an actual rust rating is found -- it is still grown, so farmers may still ask about it."),
    (90, "v1_v2_variety", "Canada: Strongfield (durum)", "Source gives no rust data at all",
     "The CFIA registration was fetched first-hand and confirms the breeder (Agriculture & Agri-Food Canada, Swift "
     "Current), application 2003-04-17 and grant of rights 2005-05-13 -- so rag_v1/v2's '2002' is wrong. But the "
     "record contains NO rust resistance ratings and NO gene identifiers; it only notes that leaf and stem rust "
     "reactions were assessed in a rust nursery near Glenlea, Manitoba. The Lr46/Yr29 and QTL claims are therefore "
     "unsupported, and a durum with no stripe rust data earns no place in this corpus."),
]

# Closed out after the verification pass: these five could not be sourced and
# were rejected on the user's go-ahead rather than left quarantined indefinitely.
REJECTED += [
    (142, "v3_cited", "Global susceptibility shift (88% of world wheat)", "Unverifiable in the cited paper",
     "Beddow et al. 2015 (Nature Plants) is login-gated and was not among the supplied PDFs; the 88% figure is "
     "widely requoted but was never seen in the paper itself. The corpus already carries verified global loss "
     "figures (5.47 Mt / USD 979M per year; the 3.2%/62.7% exposure split) that serve the same purpose."),
    (71, "v4_new", "Pakistan: PARC-developed wheat varieties", "Source unreachable + superseded",
     "ResearchGate 403 throughout. Superseded by Qamar et al. 2014 (Pak. J. Bot. 46(2)), supplied as a PDF and "
     "verified, which gives marker-confirmed Lr34/Yr18 carriers for Pakistan -- strictly better than an "
     "unqualified list of released variety names."),
    (72, "v4_new", "Pakistan: recommended varieties for irrigated Punjab", "Source unreachable + superseded",
     "Same ResearchGate source and same situation as candidate 71; likewise superseded by the Pak. J. Bot. "
     "marker data and by the Pakistani variety table (Akbar-2019, Dilkash-20, MH-21, BARS-09)."),
    (94, "v1_v2_variety", "CIMMYT: Attila", "Source not machine-readable",
     "CROPSCI-57-02-789.pdf is image-based; text extraction returns binary noise and no OCR was available. "
     "Attila is CIMMYT germplasm not grown in the target region, so the row was not worth an OCR pass."),
    (84, "v1_v2_variety", "North America: Glenn", "No gene data located",
     "No Glenn registration was among the supplied PDFs. The prior finding stands and is recorded in this file: "
     "Glenn is documented for Lr21, not the Lr16/Lr23/Yr5/Sr24 claimed in rag_v1/v2, and no Yr gene is "
     "documented for it. Not grown in the target region."),
]

# Candidates folded into another kept entry rather than carried as their own row.
MERGED = [
    (59, "WSU/USDA-ARS stripe rust forecasting programme", "monitoring_forecasting_01",
     "Duplicate of candidate 163, which describes the same programme with a fuller verbatim quote. "
     "Kept as one forecasting-methodology entry instead of two near-identical ones."),
]


# Sources I fetched and read myself, and quoted from directly. Every URL here returned
# real body text in this session; rows citing them carry verbatim source wording.
VERIFIED_SOURCES = {
    "cropprotectionnetwork.org/publications/an-overview-of-stripe-rust-of-wheat",
    "pmc.ncbi.nlm.nih.gov/articles/PMC13074340",
    "smallgrains.wsu.edu/disease-resources/foliar-fungal-diseases/stripe-rust",
    "smallgrains.wsu.edu/26rust1",
    "frac.info/fungicide-resistance-management/by-frac-mode-of-action-group",
    "pmc.ncbi.nlm.nih.gov/articles/PMC8280153",
    "fieldreport.caes.uga.edu/publications/C960",
    "ohioline.osu.edu/factsheet/plpath-cer-12",
    "mississippi-crops.com/2013/03/19/the-fungicides",
    "cimmyt.org/news/resistant-wheats-and-ethiopian-farmers-battle-deadly-fungus",
    "cimmyt.org/news/tackling-wheat-rust-diseases-requires-108-million-a-year-study-shows",
    "albertagrains.com/the-growing-point/articles-library/foliar-fungicide-q-a",
    "apsjournals.apsnet.org/doi/10.1094/PDIS-12-16-1766-RE",
    "pmc.ncbi.nlm.nih.gov/articles/PMC9437451",
    "pmc.ncbi.nlm.nih.gov/articles/PMC11990868",
    "frontiersin.org/journals/plant-science/articles/10.3389/fpls.2022.880138",
    "journals.plos.org/plosgenetics/article",
    "pmc.ncbi.nlm.nih.gov/articles/PMC7905314",
    "pjp.pakps.com/index.php/PJP/article/view/760",
    "pmc.ncbi.nlm.nih.gov/articles/PMC10748773",
    "pmc.ncbi.nlm.nih.gov/articles/PMC7943856",
    "plantpath.k-state.edu/extension/wheat-and-forages/documents/Fungicide-Efficacy-Ratings-for-Wheat-EP130.pdf",
    "pakbs.org/pjbot/PDFs/46(2)/31.pdf",
    "tribuneindia.com/news/archive/features/agriculture-department-issues-advisory",
    "ars.usda.gov/ARSUserFiles/30200510/Tawanna-Publisher3/2014%20-%20TAM%20112%20Wheat.pdf",
    "winfieldunited.com/news-and-insights/4-key-stages-to-treat-your-wheat-with-fungicides",
    "krishijagran.com/agripedia/dbw-187-karan-vandana",
}


# Candidates verified from the PDFs supplied in Content/ and extracted locally.
PDF_VERIFIED = {280, 281, 270, 271, 272, 273, 274, 275, 276, 277, 129, 63, 75, 102, 73, 97, 79, 62, 100, 95, 81, 200, 201, 202, 203, 204, 210, 211, 212, 213, 214, 215, 216, 217, 218, 219, 220, 221, 250, 251, 252, 253, 230, 231, 232, 233, 234, 235, 240, 241, 242, 243, 244, 245, 246, 260, 261, 262, 263, 264, 265, 266}


def _is_verified(url):
    if not url.strip():
        return False
    key = url.split("://", 1)[-1].rstrip("/").split("?")[0]
    return any(key.startswith(v) or v in key for v in VERIFIED_SOURCES)



# ---------------------------------------------------------------------------
# Stable id allocation.
#
# Ids must never change once published: an eval set references them for
# context_recall, and the app surfaces them as citations. Deriving an id from
# ANYTHING contextual -- row position, position among same-candidate rows,
# category membership -- means the id moves when an unrelated row is added,
# quarantined, rejected or recategorised. Both earlier schemes had this bug.
#
# So ids are allocated once, from a registry keyed on data intrinsic to the
# row (its staging candidate_id plus its topic), and persisted. Serials are
# never reused, so a retired id cannot silently come back pointing at
# different content.
# ---------------------------------------------------------------------------
REGISTRY_PATH = os.path.join(HERE, "id_registry.json")


def _norm_topic(t):
    return " ".join(t.lower().split())


def _load_registry():
    if not os.path.exists(REGISTRY_PATH):
        return {"next_serial": 1, "ids": {}}
    with open(REGISTRY_PATH, encoding="utf-8") as fh:
        return json.load(fh)


def _save_registry(reg):
    reg["ids"] = dict(sorted(reg["ids"].items(), key=lambda kv: kv[1]))
    with open(REGISTRY_PATH, "w", encoding="utf-8") as fh:
        json.dump(reg, fh, indent=2, ensure_ascii=False)
        fh.write("\n")


def _allocate(reg, cand, topic, claimed, stats):
    """Return the stable id for this row, allocating one if it is new."""
    key = f"{cand}|{_norm_topic(topic)}"
    if key in reg["ids"]:
        claimed.add(key)
        return reg["ids"][key]
    # Topic was probably reworded: adopt an unclaimed registered entry for the
    # same candidate_id rather than burning a new serial and breaking refs.
    for k, v in reg["ids"].items():
        if k.split("|", 1)[0] == str(cand) and k not in claimed:
            reg["ids"].pop(k)
            reg["ids"][key] = v
            claimed.add(key)
            stats["adopted"].append((v, topic))
            return v
    serial = reg["next_serial"]
    reg["next_serial"] = serial + 1
    rid = f"rv4_{serial:04d}"
    reg["ids"][key] = rid
    claimed.add(key)
    stats["new"].append((rid, topic))
    return rid


def write_corpus():
    """Verified rows go to the corpus files. Everything else is quarantined to
    pending_verification.csv so it cannot be ingested by accident."""
    manifest = []
    pending = []
    reg = _load_registry()
    claimed = set()
    stats = {"new": [], "adopted": []}
    for name, rows in CORPUS.items():
        path = os.path.join(HERE, f"{name}.csv")
        kept = 0
        with open(path, "w", newline="", encoding="utf-8") as fh:
            w = csv.DictWriter(fh, fieldnames=FIELDS)
            w.writeheader()
            for i, (cand, topic, content, src, conf, scope) in enumerate(rows, start=1):
                src_name, src_url = src
                rec = {
                    "id": _allocate(reg, cand, topic, claimed, stats),
                    "category": name,
                    "candidate_id": cand,
                    "topic": topic,
                    "content": " ".join(content.split()),
                    "source_name": src_name,
                    "source_url": src_url,
                    "confidence": conf,
                    "region_scope": scope,
                    "transfers_to_pakistan": _transfers(cand, scope),
                }
                if _is_verified(src_url) or cand in PDF_VERIFIED:
                    w.writerow(rec)
                    kept += 1
                else:
                    pending.append(rec)
        manifest.append((name, kept))

    retired = [k for k in reg["ids"] if k not in claimed]
    _save_registry(reg)
    if stats["new"]:
        print(f"  id registry: {len(stats['new'])} new id(s) allocated")
    if stats["adopted"]:
        print(f"  id registry: {len(stats['adopted'])} id(s) kept across a topic reword")
    if retired:
        print(f"  id registry: {len(retired)} id(s) RETIRED (row gone) - serials not reused")

    with open(os.path.join(HERE, "pending_verification.csv"), "w",
              newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=FIELDS)
        w.writeheader()
        w.writerows(pending)
    return manifest, len(pending)


def write_decisions():
    kept = {}
    for name, rows in CORPUS.items():
        for i, row in enumerate(rows, start=1):
            kept.setdefault(row[0], []).append(f"{name}_{i:02d}")

    path = os.path.join(HERE, "decisions.csv")
    with open(path, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["candidate_id", "decision", "v4_ids", "topic", "reason"])
        rows = []
        for cand, ids in kept.items():
            topic = next(r[1] for rs in CORPUS.values() for r in rs if r[0] == cand)
            rows.append([cand, "KEPT", "; ".join(ids), topic,
                         "Retained; see the confidence column in the corpus file for what was corrected or stripped."])
        for cand, ver, topic, verdict, reason in REJECTED:
            rows.append([cand, "REJECTED", "", topic, f"{verdict}. {reason}"])
        for cand, topic, target, reason in MERGED:
            rows.append([cand, "MERGED", target, topic, reason])
        rows.sort(key=lambda r: int(r[0]))
        w.writerows(rows)
    return len(kept), len(REJECTED)


if __name__ == "__main__":
    manifest, n_pending = write_corpus()
    n_kept, n_rej = write_decisions()
    total = sum(n for _, n in manifest)
    print("rag_v4 built (INGESTABLE = first-hand verified only):")
    for name, n in manifest:
        print(f"  {name}.csv: {n} rows")
    print(f"  TOTAL INGESTABLE: {total} rows")
    print(f"  pending_verification.csv: {n_pending} rows quarantined (source not yet read first-hand)")
    print(f"  decisions.csv: {n_kept} candidates kept, {n_rej} rejected at review")
