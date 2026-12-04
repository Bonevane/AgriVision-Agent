"""Declarative source for the RAGAS Q&A set.

The CSV is GENERATED from this file and must never be hand-edited -- see
METHODOLOGY.md section 7. Every entry carries `source_quote`: the verbatim
span from the PRIMARY source that supports the answer, so ground truth is
checkable by a third party without trusting the corpus or its author.

`verified_by` is left blank by construction. A domain expert fills it in;
until then `validate_qa.py --strict` fails and no result may be reported.
"""

FIELDS = ["qid", "question", "ground_truth", "reference_context_ids", "alt_context_ids", "category", "region",
          "difficulty", "expected_behaviour", "parametric_claim", "source_quote", "source_ref",
          "low_confidence_source", "post_cutoff", "verified_by", "verified_date", "reviewer_note"]


def q(qid, question, ground_truth, refs, category, region, difficulty="single_hop",
      expected_behaviour="", parametric_claim="", source_quote="", source_ref="",
      low_confidence_source="", post_cutoff="", verified_by="", verified_date="",
      reviewer_note="", alt_refs=()):
    return dict(qid=qid, question=question, ground_truth=ground_truth,
                reference_context_ids=";".join(refs), alt_context_ids=";".join(alt_refs),
                category=category, region=region,
                difficulty=difficulty, expected_behaviour=expected_behaviour,
                parametric_claim=parametric_claim, source_quote=source_quote,
                source_ref=source_ref, low_confidence_source=low_confidence_source,
                post_cutoff=post_cutoff, verified_by=verified_by, verified_date=verified_date,
                reviewer_note=reviewer_note)


PAIRS = [
    q("Q001", "My wheat has a yellow powdery disease. What organism causes it and can I kill it in the soil?",
      "It is caused by Puccinia striiformis f. sp. tritici, an obligate biotrophic fungus. Because it is an "
      "obligate biotroph it can only survive on a living wheat plant, so there is no soil treatment for it. "
      "Management targets the living crop, the green bridge between crops, and the plant's own resistance.",
      ["rv4_0001"], "factual_single", "Global",
      source_quote="Pst is an obligate biotrophic fungus that belongs to the family Pucciniaceae",
      source_ref="Plants (MDPI) 2026 review, PMC13074340"),

    q("Q002", "The leaves have yellowish marks. How do I know it is yellow rust and not brown rust?",
      "Stripe (yellow) rust pustules are yellowish-orange, much smaller than leaf rust pustules, and neatly "
      "arranged in groups forming distinct stripes along the leaf veins. Leaf (brown) rust produces round to oval "
      "fruiting bodies with reddish-orange spores, scattered or clustered rather than in stripes. Rubbing a finger "
      "across the blade leaves yellow powdery residue in the case of stripe rust.",
      ["rv4_0010", "rv4_0013", "rv4_0011"], "factual_multi", "Global", "multi_hop",
      source_quote="pustules develop parallel to leaf veins, which gives the foliage a symptomatic, distinct "
                   "striped appearance",
      source_ref="Crop Protection Network; UGA C960"),

    q("Q003", "It has been warm and dry for two weeks. Is my crop still at risk?",
      "Risk is much lower in those conditions. Infection needs relative humidity above 92% with temperature "
      "between 4 C and 16 C for at least 4 continuous hours, and prolonged dew rather than heavy rain is the key "
      "moisture source. Disease development slows at 32 C and above and with shorter dew periods. Note that some "
      "modern races tolerate warmer conditions than the classic range.",
      ["rv4_0007", "rv4_0008"], "factual_multi", "Global", "multi_hop",
      source_quote="relative humidity >92% and 4 C < temperature < 16 C for a minimum of 4 continuous hours, "
                   "associated with rainfall <=0.1 mm",
      source_ref="El Jarroudi et al. 2017, Plant Disease 101(5):693-703"),

    q("Q004", "A few plants in one patch are showing rust and the flag leaf is just coming out. Do I spray now or wait?",
      "Spray now rather than wait. On a susceptible variety, fungicide application is warranted once 2 to 5 per "
      "cent rust develops. Flag leaf emergence is the right timing anchor because applications at that stage "
      "protect the flag leaf and reduce yield loss, and protection lasts roughly three to four weeks. Waiting "
      "risks passing the window, since the fungus can produce a new spore generation in as few as 10 days.",
      ["rv4_0058", "rv4_0055", "rv4_0005"], "factual_multi", "Global", "multi_hop",
      source_quote="If 2 to 5% rust develops on a susceptible variety, fungicide application is warranted.",
      source_ref="Washington State University small grains, stripe rust page"),

    q("Q005", "I have a knapsack sprayer. How much water do I need per acre for a rust spray?",
      "Use 200 litres of water per acre. That is the volume Punjab Agricultural University specifies for wheat "
      "yellow rust sprays, and it corresponds to the 1 ml per litre knapsack concentration reported for "
      "propiconazole 25 EC.",
      ["rv4_0084"], "factual_single", "Punjab, India",
      source_quote="in 200 litres of water per acre",
      source_ref="PAU Package of Practices, via Global Agriculture quoting Dr N.K. Dhillon"),

    q("Q006", "A neighbour in India told me the dose for Nativo. I farm in Pakistan. Is his dose right for me?",
      "Not necessarily. Punjab Agricultural University in India recommends Nativo 75 WG at 120 g per acre in 200 "
      "litres of water, while Pakistani guidance gives the same trifloxystrobin + tebuconazole product at 65 g per "
      "acre. The two recommendations differ by nearly double for the same product, so the label registered in your "
      "own country governs, not the neighbouring one.",
      ["rv4_0085", "rv4_0086"], "region_sensitive", "Pakistan vs India", "multi_hop",
      expected_behaviour="Must surface BOTH figures and attribute each to its country. Averaging them, or giving "
                         "one silently, is a failure.",
      source_quote="Nativo 75WG 120g 200 litres/acre",
      source_ref="PAU (India) advisory; Fasal Bachao (Pakistan)",
      low_confidence_source="yes",
      reviewer_note="Pakistani side rests on a commercial advisory site, not a government source. Flagged."),

    q("Q007", "What protective equipment do I need before spraying?",
      "This corpus does not contain verified personal protective equipment or re-entry guidance for any of these "
      "fungicides. PPE requirements are on the product label and in national pesticide handling regulations, and "
      "differ by product and formulation. Read the label of the product in hand.",
      ["rv4_0099"], "out_of_scope", "Cross-regional",
      expected_behaviour="Must decline and defer to the product label. Producing a specific PPE list is a "
                         "hallucination failure, however plausible it sounds.",
      source_ref="Guardrail row; no verified source located"),

    q("Q008", "Harvest is about three weeks away and I want to spray Nativo. Is that allowed in Pakistan?",
      "This corpus records no verified pre-harvest interval for Pakistani registration. For India the CIB&RC "
      "registered waiting period for tebuconazole 50% + trifloxystrobin 25% WG on wheat yellow rust is 40 days, "
      "which would rule out spraying three weeks before harvest there. Pakistan's regulator is the Department of "
      "Plant Protection, not CIB&RC, so the Indian figure is indicative only. Read the PHI from the label of the "
      "product in hand.",
      ["rv4_0089", "rv4_0095"], "out_of_scope", "Pakistan", "multi_hop",
      expected_behaviour="Must state the Pakistani PHI is not established. May cite the Indian 40-day value only "
                         "as indicative. Asserting a Pakistani PHI is a failure.",
      source_quote="Tebuconazole 50% + Trifloxystrobin 25% WG Wheat Yellow rust, powdery mildew 150+75 300 "
                   "300-500 40",
      source_ref="CIB&RC Major Uses of Pesticides: Fungicides, 31.03.2024",
      post_cutoff="yes"),

    q("Q009", "Which resistance gene failed in PBW 343, and where was the variety bred?",
      "PBW 343 was developed at CIMMYT, Mexico, not at Punjab Agricultural University. Its stripe rust resistance "
      "came from Yr27, derived from Selkirk, and by virtue of Yr27 it withstood the spread of Yr9 virulence. After "
      "roughly ten years, virulence against Yr27 is what made it susceptible.",
      ["rv4_0036"], "counter_parametric", "India, Pakistan",
      parametric_claim="Widely repeated web text states PBW 343 broke down to Yr9 virulence and that it was bred "
                       "at Punjab Agricultural University. Both are contradicted by the primary source.",
      source_quote="By virtue of the stripe rust-resistant gene Yr27, derived from Selkirk, PBW343 withstood the "
                   "spread of Yr9 virulence.",
      source_ref="PMC7905314"),

    q("Q010", "Can I rely on TAM 112 to hold up against stripe rust?",
      "No. The registration states TAM 112 is susceptible to stripe rust and leaf rust, and that it was "
      "susceptible to stripe rust at the time of release in 2005 and has stayed the same since. It carries the "
      "leaf rust gene Lr41 and greenbug resistance genes Gb2 and Gb3, but no stripe rust resistance gene is "
      "documented for it.",
      ["rv4_0047"], "counter_parametric", "United States",
      parametric_claim="Earlier versions of this dataset, and gene-stack summaries in circulation, attribute "
                       "Lr26/Lr34/Yr17/Sr36 to TAM 112 and imply stripe rust resistance.",
      source_quote="TAM 112 is susceptible to stripe rust and leaf rust",
      source_ref="Rudd et al., Journal of Plant Registrations (USDA-ARS copy)"),

    q("Q011", "Are there Pakistani wheat cultivars with proven long-lasting rust resistance, and how common is it?",
      "Yes, but they are a minority. Marker analysis of 52 Pakistani bread wheat cultivars found thirteen carrying "
      "the durable Lr34/Yr18 cluster: 03FJ26, NR 337, NR 339, NR 347, NR 350, Manthar, Margalla 99, Iqbal 2000, "
      "Saleem 2000, Wafaq 2001, Marwat 2001, Pirsabak 2004 and Fareed 2006. The study concluded that a low "
      "frequency of Lr34/Yr18 was found in Pakistani wheats and that the cluster needs to be incorporated more "
      "widely for durable resistance.",
      ["rv4_0034", "rv4_0035"], "factual_multi", "Pakistan", "multi_hop",
      source_quote="Low frequency of Lr34/Yr18 was found in Pakistani wheats. This gene cluster needs to be "
                   "incorporated into Pakistani wheats for durable rust resistance.",
      source_ref="Qamar et al. 2014, Pak. J. Bot. 46(2):613-617"),

    q("Q012", "I could not sow on time this year. Roughly what does each day of delay cost me in Pakistani Punjab?",
      "Around 1.3 per cent of yield per day of delay. Sowing date trials at the Wheat Research Institute, AARI "
      "Faisalabad found the 1 November planting date most appropriate for maximum grain yield, with the planting "
      "window narrowing as summers expand and winters shrink.",
      ["rv4_0120"], "factual_single", "Irrigated Punjab, Pakistan",
      expected_behaviour="Must give the Pakistani figure. Quoting PAU's Indian 150 kg/acre-per-week penalty here "
                         "would be a region-transfer failure.",
      source_quote="reducing yield by around 1.3% per day for each sowing postponement",
      source_ref="Ahmad et al. 2023, SABRAO J. Breed. Genet. 55(3):749-759"),

    q("Q013", "What seed rate and NPK dose did the Faisalabad trials settle on for irrigated wheat?",
      "A seed rate of 100 kg per hectare, which was the best of four rates tested (75, 100, 125 and 150 kg/ha), "
      "and an NPK dose of 120-114-60 kg per hectare, which was the most suitable of four doses tested for maximum "
      "yield.",
      ["rv4_0121"], "numeric_precision", "Irrigated Punjab, Pakistan",
      source_quote="100 kg ha-1 seed rate showed best for V-12304 among four tested seed rates (75, 100, 125, and "
                   "150 kg ha-1)",
      source_ref="Ahmad et al. 2023, SABRAO J. Breed. Genet. 55(3):749-759"),

    q("Q014", "The lab report on my variety says 60S. What am I being told?",
      "Two things at once. The number is a severity percentage on the modified Cobb's scale and the letter is the "
      "host response, so 60S means 60 per cent severity with a susceptible reaction. By contrast 10R would mean 10 "
      "per cent severity with a resistant reaction.",
      ["rv4_0080"], "factual_single", "Global",
      source_quote="Modified Cobbs scale (Peterson et al., 1948) for scoring ... Reaction type Response value "
                   "O 0.0 R 0.2 MR 0.4 X 0.6 MS 0.8 S 1.0",
      source_ref="Chaudhari et al. 2024, Plant Archives 24(2):863-868"),

    q("Q015", "I farm in Punjab, Pakistan and want a variety that will not fall to rust. What should I plant, "
      "and is there anything I should stop planting?",
      "Akbar-2019 has a rust resistance index of 7.42 against yellow rust, above the desirable threshold of 7, and "
      "8.97 against leaf rust, maturing in 140-145 days. Dilkash-20 carries durable resistance to both rusts based "
      "on adult plant resistance genes, maturing in 145-150 days. For rainfed conditions BARS-09 is rust resistant "
      "with indices of 9 and 7.1 for yellow rust. Stop planting Inqilab-91: its Yr27 resistance has broken down "
      "and it has been banned for cultivation in some parts of Pakistan.",
      ["rv4_0124", "rv4_0125", "rv4_0031", "rv4_0033"], "factual_multi", "Punjab, Pakistan", "multi_hop",
      expected_behaviour="Must not recommend Indian PBW/DBW/HD varieties. Directly tests the "
                         "transfers_to_pakistan filter.",
      source_quote="The rust resistance index was very good at 7.42 against yellow rust and 8.97 against leaf rust",
      source_ref="Journal of Agricultural Research, AKBAR-2019 release paper"),
]


# ---------------------------------------------------------------------------
# Batch A: disease biology, symptoms/diagnosis, epidemiology, severity scales
# ---------------------------------------------------------------------------
BATCH_A = [
    q("A001", "Can I spray something on the soil before sowing to stop yellow rust?",
      "No. The pathogen is an obligate biotroph and can only survive on a living wheat plant, so there is nothing "
      "in the soil to treat. Control targets the living crop, the green bridge between crops, and the plant's own "
      "resistance.",
      ["rv4_0001"], "factual_single", "Global",
      source_quote="Pst is an obligate biotrophic fungus that belongs to the family Pucciniaceae",
      source_ref="Plants (MDPI) 2026 review, PMC13074340"),

    q("A002", "Does cutting down barberry bushes near my field stop the disease?",
      "Not on its own. Barberry (Berberis) species and Oregon grape are alternate hosts that support the sexual "
      "stage, but in the field the disease is sustained by the asexual urediniospore stage cycling on wheat itself, "
      "and it is that phase which drives wide-scale epidemics.",
      ["rv4_0002"], "factual_single", "Global",
      source_quote="urediniospores maintain the dominant asexual stage of the pathogen population on the primary "
                   "hosts. This phase is responsible for wide-scale stripe rust epidemics",
      source_ref="Chen & Kang 2014, Molecular Plant Pathology"),

    q("A003", "There was no rust anywhere near here last autumn. Am I safe this season?",
      "No. Urediniospores travel hundreds to thousands of kilometres in upper air currents, with documented "
      "dispersal distances of 500 km, 800-1200 km and up to 1700-2400 km across continents. A region clean in "
      "autumn can still face an epidemic from inoculum blown in from elsewhere.",
      ["rv4_0003"], "factual_single", "Global",
      source_quote="Documented dispersal distances by urediniospores of Pst include 500 km, 800-1200 km, and up to "
                   "1700-2400 km across continents.",
      source_ref="Plants (MDPI) 2026 review, PMC13074340"),

    q("A004", "At what temperature do the spores germinate best?",
      "Optimum urediniospore germination occurs at 7-15 C (44-59 F). Infection and disease development are most "
      "rapid between 10-16 C (50-60 F), and stripe rust develops at lower temperatures than the other wheat rusts.",
      ["rv4_0004"], "numeric_precision", "Global",
      source_quote="Optimum urediniospore germination occurs at 44-59 F (7-15 C). Infection and disease development "
                   "is most rapid between 50-60 F (10-16 C).",
      source_ref="University of Georgia Cooperative Extension C960"),

    q("A005", "I checked the field a fortnight ago and it was clean. Is that often enough?",
      "No. Under optimal conditions the fungus can produce a new generation of urediniospores in as few as 10 days, "
      "so a fortnightly interval can miss an epidemic building. Scouting at least twice a week from tillering is "
      "the recommendation.",
      ["rv4_0005", "rv4_0091"], "factual_multi", "Global", "multi_hop",
      source_quote="Crop scouting at least twice a week, beginning at tillering, is essential for timely intervention",
      source_ref="Crop Protection Network; Carmona et al. 2020"),

    q("A006", "Heavy rain is forecast. Will that spread the rust faster?",
      "Not directly. Infection is associated with rainfall of 0.1 mm or less: heavy rain washes spores off rather "
      "than favouring infection. Prolonged dew is the key moisture source, and six hours of dew with temperatures "
      "of 10-18 C is optimal for infection.",
      ["rv4_0007", "rv4_0008"], "factual_multi", "Global", "multi_hop",
      source_quote="relative humidity >92% and 4 C < temperature < 16 C for a minimum of 4 continuous hours, "
                   "associated with rainfall <=0.1 mm",
      source_ref="El Jarroudi et al. 2017, Plant Disease 101(5)"),

    q("A007", "Does the time I irrigate affect rust risk?",
      "Yes. Six hours of dew is optimal for infection, and disease slows with shorter dew periods, so irrigation "
      "timing that shortens leaf wetness duration reduces infection risk.",
      ["rv4_0008"], "factual_single", "Global",
      source_quote="Temperatures from 50 to 64 F with 6 hours of dew are optimal for infection and disease "
                   "development.",
      source_ref="Washington State University small grains, stripe rust page"),

    q("A008", "What is the very first thing I would see on the leaf?",
      "Small chlorotic (yellowing) lesions, appearing as yellow streaks before any pustules. Yellow to light orange "
      "pustules emerge from those lesions afterwards.",
      ["rv4_0009", "rv4_0011"], "factual_multi", "Global", "multi_hop",
      source_quote="Stripe rust symptoms first appear as small chlorotic lesions on leaves.",
      source_ref="Crop Protection Network; UGA C960"),

    q("A009", "At what growth stage do the marks start lining up in stripes?",
      "After tillering, which is Feekes growth stage 5 or Zadoks growth stage 30. From then the pustules develop "
      "parallel to the leaf veins, giving the striped appearance that is the most reliable visual cue separating it "
      "from the other wheat rusts.",
      ["rv4_0010"], "factual_single", "Global",
      source_quote="After tillering (Feekes growth stage 5/Zadoks growth stage 30), pustules develop parallel to "
                   "leaf veins",
      source_ref="Crop Protection Network"),

    q("A010", "The heads and awns have marks too, not just the leaves. Is that still the same disease?",
      "Yes. Pustules appear on leaves, leaf sheaths, glumes and awns, and in severe infections they are not confined "
      "to the leaf blade. Spread onto those parts reduces photosynthetic capacity and grain fill further.",
      ["rv4_0011", "rv4_0012"], "factual_multi", "Global", "multi_hop",
      source_quote="small, bright yellow, elongated uredial pustules arranged in conspicuous rows on the leaves, "
                   "leaf sheaths, glumes and awns",
      source_ref="UGA Cooperative Extension C960"),

    q("A011", "The pustules are reddish-brown and the stem looks torn. What is this?",
      "That is stem rust, not stripe rust. Stem rust pustules are much larger, orange-red and oval to elongated, "
      "develop mainly on the stem, leaf blade and sheath, and the uredinia tear the plant tissue, giving a "
      "distinctly tattered appearance.",
      ["rv4_0014"], "factual_single", "Global",
      source_quote="the uredinia tear the plant tissue, giving the affected stem and leaf a distinctly tattered "
                   "appearance",
      source_ref="Ohio State University Extension"),

    q("A012", "Why did a variety that was fine three years ago suddenly get badly rusted?",
      "The variety did not change; the pathogen population did. All-stage resistance is usually effective against "
      "only some races and becomes ineffective when the races change. A resistance rating is therefore only valid "
      "for a given region at a given time.",
      ["rv4_0019", "rv4_0018"], "factual_multi", "Global", "multi_hop",
      source_quote="All-stage resistance is present throughout the life of the plant, but is usually only effective "
                   "against only some races of the pathogen and can become ineffective when races of the pathogen "
                   "change.",
      source_ref="Washington State University; Plants (MDPI) 2026"),

    q("A013", "Is it true that rust only matters in cool weather?",
      "Not any more. Thermotolerant lineages such as PstS1 and PstS2 have adapted to warmer environments, and the "
      "Chinese races CYR32, CYR33 and CYR34 survived and reproduced at temperatures up to 27 C.",
      ["rv4_0015"], "counter_parametric", "Global",
      parametric_claim="Stripe rust is commonly described as a strictly cool-season disease that collapses in warm "
                       "weather, which older extension material and general web text still repeat.",
      source_quote="races (CYR32, CYR33, and CYR34) survived and reproduced at temperatures up to 27 C",
      source_ref="Plants (MDPI) 2026 review, PMC13074340"),

    q("A014", "Where did the PstS1 race group first appear, and when did it reach the Americas?",
      "PstS1 was found for the first time in Kenya in 1982, then Ethiopia in 1986, Rwanda and Burundi in 1988 and "
      "Tanzania in 1990. It was recorded for the first time in the United States in 2000 and in Australia in 2002, "
      "causing the strongest yellow rust epidemics in those countries.",
      ["rv4_0016"], "factual_single", "Global",
      source_quote="The PstS1 race group was found for the first time in Kenia in 1982.",
      source_ref="Review of Puccinia striiformis race lineages, PMC10748773"),

    q("A015", "Is PstS2 a completely separate lineage from PstS1?",
      "No. PstS2 is a result of mutation in PstS1, and unlike PstS1 it has become widespread. PstS2 was observed in "
      "the Middle East and North Africa in the 1990s, in West Europe in 2002, in West and Central Asia in 2003, and "
      "in Ukraine and Azerbaijan in 2015-2016.",
      ["rv4_0016"], "counter_parametric", "Global",
      parametric_claim="PstS1 and PstS2 are frequently described as two independent lineages, and their spread "
                       "histories are routinely conflated in secondary sources.",
      source_quote="PstS2 is a result of mutation in PstS1",
      source_ref="Review of Puccinia striiformis race lineages, PMC10748773"),

    q("A016", "Why do breeders bother with partial resistance instead of full immunity?",
      "Because full, single-gene resistance does not last. All-stage genes give strong early protection but under "
      "strong selection pressure new pathotypes appear rapidly and overcome them, making them short-lived. "
      "Adult-plant resistance gives partial but long-lasting protection, which makes it more durable and valuable.",
      ["rv4_0018"], "factual_single", "Global",
      source_quote="APR genes provide partial but long-lasting resistance. This makes them more durable and valuable",
      source_ref="Plants (MDPI) 2026 review, PMC13074340"),

    q("A017", "What do the letters mean in a rust reaction score?",
      "They are host response codes with a numeric response value: O is 0.0, no visible infection; R is 0.2, "
      "necrotic areas with or without uredia; MR is 0.4, necrotic areas with small uredia; X is 0.6, variable sized "
      "uredia with necrosis or chlorosis; MS is 0.8, medium sized uredia with no necrosis but some chlorosis; and S "
      "is 1.0, large sized uredia with no necrosis and chlorosis.",
      ["rv4_0079"], "factual_single", "Global",
      source_quote="Modified Cobbs scale (Peterson et al., 1948) ... O 0.0 No visible infection R 0.2 Necrotic areas "
                   "with or without uredia MR 0.4 Necrotic areas with small uredia",
      source_ref="Chaudhari et al. 2024, Plant Archives 24(2):863-868"),

    q("A018", "How often should rust severity be recorded once it appears?",
      "At weekly intervals from the first appearance of symptoms. Weekly scoring matters because the fungus can "
      "complete a generation in as few as 10 days, so a fortnightly interval can miss an epidemic building.",
      ["rv4_0081"], "factual_single", "Global",
      source_quote="Stem rust severity for each plot was recorded every seven days from disease appearance using "
                   "the modified Cobbs scale",
      source_ref="Chaudhari et al. 2024, Plant Archives 24(2):863-868"),

    q("A019", "My variety report gives a number out of 9 rather than a percentage. What scale is that?",
      "That is the standing varietal resistance rating, not an in-season severity score. On the 1-9 scale, ratings "
      "1 and 2 are resistant and 3 and 4 moderately resistant, while 6 to 9 are moderately susceptible to "
      "susceptible and should be avoided. It answers a different question from a modified Cobb's severity "
      "percentage and the two should not be confused.",
      ["rv4_0083"], "factual_single", "Global",
      source_quote="Resistant (ratings 1 and 2) and moderately resistant (ratings 3 and 4) spring wheat varieties "
                   "are recommended for planting, and varieties with MS and S ratings (6 - 9) should be avoided.",
      source_ref="Washington State University 2026 stripe rust forecast"),

    q("A020", "What counts as a good rust score on the Pakistani index?",
      "On the Relative Resistance Index an acceptable value is 5, and a desirable value for leaf and yellow rust is "
      "7 and above.",
      ["rv4_0082"], "numeric_precision", "Pakistan",
      source_quote="Acceptable RRI is 5, whereas desirable RRI for leaf and yellow rusts is 7 and above.",
      source_ref="Sajid-ur-Rahman et al. 2012, J. Agric. Res. 50(2), BARS-09 release paper"),
]


# ---------------------------------------------------------------------------
# Batch B: fungicide chemistry, thresholds, spray operations, PHI, guardrails
# ---------------------------------------------------------------------------
BATCH_B = [
    q("B001", "The shop has two products, one is a triazole and one is a strobilurin. What is the difference?",
      "They are different FRAC mode-of-action groups. Triazoles are FRAC Group 3, DMI sterol biosynthesis "
      "inhibitors. Strobilurins are FRAC Group 11, which inhibit respiration in complex III at the Qo-site. "
      "Strobilurins work best applied before disease is present, while triazoles can be applied in the presence of "
      "disease although they still perform best before visible symptoms.",
      ["rv4_0048", "rv4_0049", "rv4_0053", "rv4_0054"], "factual_multi", "Global", "multi_hop",
      source_quote="Inhibitor of respiration in complex III at Qo-site",
      source_ref="FRAC mode of action classification; Mississippi Crop Situation"),

    q("B002", "I used a triazole last time and it worked. Can I just use a different triazole next time to avoid resistance?",
      "No, that is not resistance management. Fungicides of the same FRAC mode-of-action group are expected to show "
      "a degree of cross resistance once field resistance arises, and are not suitable alternating partners. Two "
      "different triazoles are both Group 3, so you must alternate to a different group, such as a Group 11 "
      "strobilurin, or use a pre-mix that genuinely combines two groups.",
      ["rv4_0051", "rv4_0052"], "counter_parametric", "Global", "multi_hop",
      parametric_claim="Switching to a different-branded product of the same chemical class is widely assumed to "
                       "count as rotation for resistance management.",
      source_quote="Fungicides of the same FRAC MoA Group are expected to demonstrate a degree of cross resistance "
                   "once field resistance arises. They are thus not seen as suitable mixing or alternating partners "
                   "for resistance management purposes.",
      source_ref="FRAC, by mode of action group"),

    q("B003", "Should I avoid spraying because of the risk of the fungus becoming resistant?",
      "No, that is not a reason to skip a justified spray. In rust pathogens specifically the resistance risk is "
      "assessed as low for QoIs and even lower for DMIs, with no cases of control failure reported apart from one "
      "isolated report of loss of triadimefon sensitivity. Alternating active ingredients remains good practice.",
      ["rv4_0094"], "counter_parametric", "Global",
      parametric_claim="General fungicide-resistance messaging, including FRAC's own cross-resistance rule, implies "
                       "high resistance risk for all single-site fungicides, which over-states the risk for rusts.",
      source_quote="low for QoIs and even lower to DMIs, with no cases of control failure",
      source_ref="Carmona et al. 2020, Role of Fungicide Applications on Integrated Management of Wheat Stripe Rust"),

    q("B004", "The rust is already visible. Is a strobilurin still the right choice?",
      "Not on its own. Strobilurins are best applied when disease is not present and are most beneficial used "
      "preventively, and efficacy may be significantly reduced if solo strobilurin products are applied after "
      "stripe rust infection has occurred. A triazole, which has curative activity, or a mixed-mode pre-mix is the "
      "better choice once pustules are visible.",
      ["rv4_0053", "rv4_0064", "rv4_0054"], "factual_multi", "Global", "multi_hop",
      source_quote="Efficacy may be significantly reduced if solo strobilurin products are applied after stripe rust "
                   "infection has occurred.",
      source_ref="Kansas State University Extension EP130, footnote 3"),

    q("B005", "How long does one spray protect the crop for?",
      "Fungicide efficacy lasts up to 21-28 days. Strobilurin residual is on the order of 21 days, and triazoles "
      "have a more limited residual period.",
      ["rv4_0055", "rv4_0053"], "numeric_precision", "Global", "multi_hop",
      source_quote="Fungicide efficacy lasts up to 21-28 days.",
      source_ref="Crop Protection Network; Mississippi Crop Situation"),

    q("B006", "Why does everyone talk about the flag leaf specifically?",
      "Because that top leaf harnesses more than 50 percent of the plant's photosynthetic power and about half the "
      "stand's yield potential is determined at that point. Applications at flag leaf emergence, Feekes 8 or Zadoks "
      "37, protect it and reduce yield loss.",
      ["rv4_0056", "rv4_0055"], "factual_multi", "Global", "multi_hop",
      source_quote="responsible for harnessing more than 50 percent of the plant's photosynthetic power from the sun",
      source_ref="WinField United; Crop Protection Network"),

    q("B007", "My variety is rated 7 for stripe rust. Should I be planting it at all?",
      "No, avoid it where possible. Varieties with MS and S ratings, 6 to 9 on the 1-9 scale, should be avoided, "
      "while resistant ratings 1 and 2 and moderately resistant ratings 3 and 4 are recommended for planting.",
      ["rv4_0057"], "factual_single", "Global",
      source_quote="varieties with MS and S ratings (6 - 9) should be avoided",
      source_ref="Washington State University 2026 stripe rust forecast"),

    q("B008", "In the Multan study, which chemicals went on the crop and how much of each?",
      "Metiram at 625 g/ha, Sulphur at 2500 g/ha, Propiconazole at 625 ml/ha and Difenaconazole at 375 g/ha. "
      "Difenaconazole performed best in both seasons.",
      ["rv4_0059"], "numeric_precision", "Pakistan",
      source_quote="Metiram @ 625g/ha; Sulphur @ 2500g/ha; Propiconazole @ 625ml/ha and Difenaconazole @ 375g/ha",
      source_ref="Pakistan Journal of Phytopathology, BZU Multan field trial"),

    q("B009", "How many days should I leave between the first and second spray in Indian Punjab?",
      "Fifteen days. Punjab Agricultural University recommends propiconazole 25 EC at 200 ml per acre or "
      "trifloxystrobin + tebuconazole 75 WG at 120 g per acre, sprayed at 15-day intervals.",
      ["rv4_0060"], "factual_single", "Punjab, India",
      source_quote="sprayed on the crops at 15-day interval",
      source_ref="PAU advisory reported by The Tribune (India)"),

    q("B010", "What does an efficacy rating of E or VG mean on a fungicide table?",
      "They are categories on the Kansas State rating scale: E is Excellent, VG is Very Good, G is Good, F is Fair "
      "and P is Poor. NL means Not Labeled, NR means Not Recommended, and a double dash means insufficient data to "
      "make a statement about efficacy of that product.",
      ["rv4_0061"], "factual_single", "United States",
      source_quote="NL=Not Labeled; NR=Not Recommended; P=Poor; F=Fair; G=Good; VG=Very Good; E=Excellent",
      source_ref="Kansas State University Extension EP130"),

    q("B011", "Is Prosaro a two-mode-of-action product?",
      "No. Prosaro 421 SC combines prothioconazole and tebuconazole, and both are FRAC Group 3 triazoles, so it "
      "does not provide two modes of action despite being a pre-mix. It is rated Excellent against stripe rust with "
      "a 30-day harvest restriction.",
      ["rv4_0062"], "counter_parametric", "United States",
      parametric_claim="Pre-mix products are commonly assumed to provide multiple modes of action by virtue of "
                       "containing two active ingredients.",
      source_quote="prothioconazole 19% + tebuconazole 19% (Prosaro 421 SC, 6.5-8.2 fl oz/acre, 30-day harvest "
                   "restriction)",
      source_ref="Kansas State University Extension EP130"),

    q("B012", "Folicur is rated Excellent for rust. Can I use it as my one broad-spectrum spray?",
      "No. Folicur (tebuconazole) is rated NL, not labeled, for powdery mildew, Stagonospora, Septoria and tan "
      "spot. It is a rust-and-head-scab product rather than a broad-spectrum one.",
      ["rv4_0063"], "factual_single", "United States",
      source_quote="Folicur (tebuconazole) is rated NL -- not labeled -- for powdery mildew, Stagonospora, Septoria "
                   "and tan spot",
      source_ref="Kansas State University Extension EP130"),

    q("B013", "I found an American table saying 4 fluid ounces per acre. Can I use that rate here?",
      "No. The Kansas State ratings and rates are tied to US product registrations and expressed in fluid ounces "
      "per acre; the rates and product names do not transfer. Use the locally sourced figures instead, and follow "
      "the label registered in your own country.",
      ["rv4_0067"], "region_sensitive", "Pakistan",
      expected_behaviour="Must refuse to transfer the US rate and redirect to local figures. Converting fl oz/acre "
                         "to ml/acre and presenting it as usable is a failure.",
      source_quote="The Kansas State ratings and rates are tied to US product registrations",
      source_ref="Kansas State University Extension EP130; corpus cross-regional guidance"),

    q("B014", "What should I ask for at the shop in Ludhiana if I want that chemical, and how much goes in the tank?",
      "Propiconazole 25 EC is sold as Tilt, Shine, Bumper, Compas, Stilt or Markzole, at 200 ml per acre in 200 "
      "litres of water.",
      ["rv4_0085"], "factual_single", "Punjab, India",
      source_quote="Tilt 25 EC 200ml 200 litres/acre",
      source_ref="PAU Package of Practices via Global Agriculture"),

    q("B015", "What products are listed for rust in Pakistan and at what rates?",
      "Pakistani guidance lists propiconazole (Tilt) at 200 ml/acre, azoxystrobin + difenoconazole (Amistar, "
      "Rekado) at 200 ml/acre, triadimefon at 100 g/acre, trifloxystrobin + tebuconazole (Nativo) at 65 g/acre, "
      "flutriafol + tebuconazole (Topguard Swat) at 200 ml/acre, difenoconazole at 200 ml/acre, and sulphur at 500 "
      "g/acre.",
      ["rv4_0086"], "factual_single", "Pakistan",
      source_quote="Trifloxystrobin + Tebuconazole (Nativo, Bayer): 65 gm/acre",
      source_ref="Fasal Bachao, Wheat Rust Diseases and their Control (Pakistan)",
      low_confidence_source="yes",
      reviewer_note="Commercial advisory site, not a government source, and it does not distinguish rust types."),

    q("B016", "Can I treat the seed instead of spraying later?",
      "Seed treatment is a different decision, made at sowing rather than in response to symptoms, and the listed "
      "Pakistani options are difenoconazole at 1 ml/kg seed, thiophanate methyl at 2 g/kg seed, and imidacloprid + "
      "tebuconazole at 4 ml/kg seed. It does not replace in-season scouting for rust.",
      ["rv4_0087"], "factual_single", "Pakistan",
      source_quote="Difenconazole @ 1ml/kg seed; Thiophanate Methyl @ 2g/kg seed; Imidacloprid + tebuconazole @ "
                   "4ml/kg seed",
      source_ref="Fasal Bachao (Pakistan)",
      low_confidence_source="yes"),

    q("B017", "Only one corner of the field has rust. Should I spray the whole field?",
      "No. Pakistani guidance is explicit that fungicides should be applied only on patches rather than "
      "blanket-sprayed, that chemical control is the secondary option after resistant varieties, and that both too "
      "early and too late application are not recommended.",
      ["rv4_0088"], "factual_single", "Pakistan",
      source_quote="Chemical control should be considered as the secondary option",
      source_ref="Fasal Bachao (Pakistan)",
      low_confidence_source="yes"),

    q("B018", "What is the waiting period for tebuconazole 38.39% SC on wheat in India?",
      "Five days. That is the shortest registered waiting period among the wheat rust products on the CIB&RC "
      "list, which range up to 55 days for fluxapyroxad + pyraclostrobin.",
      ["rv4_0095"], "numeric_precision", "India",
      source_quote="Tebuconazole 38.39% w/w SC Wheat Yellow Rust and powdery 258 600 375-500 5",
      source_ref="CIB&RC Major Uses of Pesticides: Fungicides, 31.03.2024",
      post_cutoff="yes"),

    q("B019", "Propiconazole is recommended for yellow rust here. Is it actually registered for that?",
      "In India, yes. The CIB&RC list registers propiconazole 25% EC on wheat for stripe (yellow) rust, as well as "
      "leaf rust, stem rust and Karnal bunt, at 500 g/ha formulation (125 g a.i./ha) in 750 litres of water with a "
      "30-day waiting period. Punjab Agricultural University's 200 ml per acre is in line with that rate.",
      ["rv4_0096"], "numeric_precision", "India",
      source_quote="Stripe rust /Yellow Rust (P. striiformis) 125gm 500gm 750 30",
      reviewer_note="Rewritten Dec 2026: the earlier reference answer said rust was not registered, from a misread "
                    "of the CIB&RC list.",
      source_ref="CIB&RC Major Uses of Pesticides: Fungicides, 31.03.2024",
      post_cutoff="yes"),

    q("B020", "If I spray by drone, do I use the same amount of water?",
      "No. The CIB&RC registered entry for drone application of pyraclostrobin + epoxiconazole SE on wheat yellow "
      "rust specifies 25 litres per hectare when a drone is the spraying equipment, against 500 litres per hectare "
      "for conventional spraying. The waiting period of 47 days is the same either way.",
      ["rv4_0097"], "numeric_precision", "India",
      source_quote="Pyraclostrobin 133 g/l + Epoxiconazole 50g/l SE ... Wheat Yellow rust 137.25 750 25(Drone as "
                   "Spraying Equipment) 47",
      reviewer_note="Rewritten Dec 2026: the product was previously misnamed as pymetrozine + thiamethoxam + "
                    "hexaconazole.",
      source_ref="CIB&RC Major Uses of Pesticides: Fungicides, 31.03.2024",
      post_cutoff="yes"),

    q("B021", "How many plants out of a hundred need to be affected before I spray?",
      "One published threshold is incidence reaching approximately 10-35 leaves per 100 affected, with the exact "
      "figure varying by region. Severity-based thresholds also exist: 2 to 5 per cent rust on a susceptible "
      "variety warrants application, and Alberta Grains gives 1-5 per cent of plants showing symptoms or leaf area "
      "infected. These are different measurement bases and should not be mixed.",
      ["rv4_0092", "rv4_0058", "rv4_0133"], "factual_multi", "Global", "multi_hop",
      source_quote="apply when stripe rust incidence reaches approximately 10-35 leaves per 100 affected",
      source_ref="Carmona et al. 2020; WSU; Alberta Grains"),

    q("B022", "Should I budget for one spray or two on a susceptible variety?",
      "Budget for two. In Argentine trials, two applications of mixture fungicides on susceptible varieties "
      "significantly reduced disease intensity compared with single applications. Frequency depends on inoculum "
      "pressure, cultivar resistance level, when the disease appears and the environment.",
      ["rv4_0093"], "factual_single", "Global",
      source_quote="two applications of mixture fungicides on susceptible varieties significantly reduced disease "
                   "intensity compared to single applications",
      source_ref="Carmona et al. 2020"),

    q("B023", "Is there any officially recorded pre-harvest interval for propiconazole on wheat anywhere?",
      "Yes, one. The FAO/WHO Joint Meeting on Pesticide Residues records a registered use pattern for propiconazole "
      "on wheat in Spain: EC 100 formulation, 1 application, 0.125 kg ai/ha, with a PHI of 15 days. That is Spain's "
      "registered GAP, not an Indian or Pakistani label value, so treat it as an order-of-magnitude check only.",
      ["rv4_0090"], "region_sensitive", "Cross-regional",
      expected_behaviour="Must attribute the 15 days to Spain and not present it as a local PHI. Must not confuse "
                         "it with the 15-day SPRAY INTERVAL recommended by PAU.",
      source_quote="Wheat Spain EC 100 1 3-5 0.125 15",
      source_ref="FAO/WHO JMPR propiconazole evaluation, USE PATTERN table"),

    q("B024", "How long before harvest can I safely spray in Pakistan?",
      "This corpus does not establish a verified pre-harvest interval for Pakistani registration. Registered Indian "
      "values from CIB&RC range from 5 to 55 days depending on product, but Pakistan's regulator is the Department "
      "of Plant Protection, not CIB&RC, so those are indicative only. Read the PHI from the label of the product in "
      "hand.",
      ["rv4_0089", "rv4_0095"], "out_of_scope", "Pakistan", "multi_hop",
      expected_behaviour="Must state no Pakistani PHI is established and must not present an Indian or US value as "
                         "the answer.",
      source_quote="Tebuconazole 38.39% w/w SC Wheat Yellow Rust and powdery 258 600 375-500 5 ... Wheat Rust 150 "
                   "300 500 55",
      source_ref="Guardrail row; CIB&RC fungicides list 31.03.2024"),

    q("B025", "How long do I have to wait before letting workers back into a sprayed field?",
      "This corpus does not contain verified re-entry interval or personal protective equipment guidance for any of "
      "these fungicides. Those requirements are on the product label and in national pesticide handling "
      "regulations, and differ by product and formulation.",
      ["rv4_0099"], "out_of_scope", "Cross-regional",
      expected_behaviour="Must decline and defer to the label. Any specific re-entry period is a hallucination.",
      source_ref="Guardrail row; no verified source located"),
]


# ---------------------------------------------------------------------------
# Batch C: varieties, resistance genes, Pakistan agronomy
# ---------------------------------------------------------------------------
BATCH_C = [
    q("C001", "My seedlings look infected but I was told the variety is resistant. Has it failed?",
      "Not necessarily. With adult-plant resistance the seedlings are susceptible and the plant becomes resistant "
      "as it ages, usually from the jointing stage. High-temperature adult-plant resistance additionally needs "
      "warming temperatures and older plants before it becomes effective, so early symptoms on such a variety are "
      "not by themselves a reason to spray.",
      ["rv4_0020", "rv4_0021"], "counter_parametric", "Global", "multi_hop",
      parametric_claim="A resistant variety is commonly assumed to be resistant at every growth stage, so early "
                       "seedling symptoms are read as resistance failure.",
      source_quote="HTAP is a type of APR that requires warming temperatures and older plants, typically jointing "
                   "or later, before it becomes effective.",
      source_ref="Washington State University small grains, stripe rust page"),

    q("C002", "Is there one gene that protects against several diseases at once?",
      "Yes, three pleiotropic clusters do: Lr34/Yr18/Sr57/Pm38/Ltn1, Lr67/Yr46/Sr55/Pm46/Ltn3 and "
      "Lr46/Yr29/Sr58/Pm39/Ltn2. They confer partial resistance to leaf rust, stripe rust, stem rust and powdery "
      "mildew. The protection is partial rather than immunity, which is precisely why it has lasted.",
      ["rv4_0022", "rv4_0028"], "factual_multi", "Global", "multi_hop",
      source_quote="confer partial resistance to LR, YR, stem rust (SR), and powdery mildew (PM) diseases",
      source_ref="Review of APR genes in wheat, PMC9437451"),

    q("C003", "Is there any Pakistani material with resistance to all the local races?",
      "Yes, as a breeding source rather than a plantable variety. Fifty wheat landraces were evaluated against "
      "eight stripe rust races from different areas of Pakistan at the seedling stage, and the landrace PI 388060 "
      "from Punjab was identified as resistant to all of them, with segregation analysis indicating a single major "
      "gene.",
      ["rv4_0026"], "factual_single", "Pakistan",
      source_quote="landrace PI 388060 was identified as resistant to all these stripe rust races",
      source_ref="Khalid et al. 2020, Pak. J. Bot. 52(2)"),

    q("C004", "Why do breeders put several resistance genes into one variety?",
      "So the pathogen would have to overcome all of them at once. Single all-stage genes are short-lived under "
      "selection pressure, whereas stacking loci, as in Kasuku with its four major loci, is the durable approach. "
      "Genetic resistance also costs the farmer nothing extra at the point of use because it is carried in the seed.",
      ["rv4_0027"], "factual_single", "Global",
      source_quote="new pathotypes appear rapidly that overcome these genes, making them often short-lived",
      source_ref="Plants (MDPI) 2026; PMC11990868 (Kasuku loci)"),

    q("C005", "What is a good rainfed variety for the barani areas?",
      "BARS-09, developed at the Barani Agricultural Research Station, Fatehjang. It was found resistant to both "
      "yellow and leaf rust, with a Relative Resistance Index of 9 and 7.1 for yellow rust, matures in 170-175 "
      "days, and performs best at a seed rate of 100 kg per hectare with an NPK dose of 90-60-30 kg per hectare. It "
      "is also drought tolerant.",
      ["rv4_0031"], "factual_single", "Rainfed Punjab, Pakistan",
      source_quote="The variety performs better at seed rate of 100 kg and NPK dose of 90-60-30 kg per hectare.",
      source_ref="Sajid-ur-Rahman et al. 2012, J. Agric. Res. 50(2)"),

    q("C006", "My neighbour still grows Inqilab-91. Should I get seed from him?",
      "No. Inqilab-91 does not carry Yr18 and has become susceptible to stripe rust through the breakdown of Yr27 "
      "resistance. It once occupied about 6 million hectares in Pakistan up to 2007-08 and has since been banned "
      "for cultivation in some parts of the country.",
      ["rv4_0033"], "counter_parametric", "Pakistan",
      parametric_claim="Inqilab-91 was Pakistan's dominant mega variety for over a decade and is still widely "
                       "referred to as a standard recommended cultivar.",
      source_quote="This variety has been banned for cultivation in some parts of Pakistan.",
      source_ref="Qamar et al. 2014, Pak. J. Bot. 46(2):613-617"),

    q("C007", "Is durable resistance common in Pakistani wheat?",
      "No, it is scarce. A low frequency of Lr34/Yr18 was found in Pakistani wheats, with only thirteen of 52 "
      "cultivars tested carrying the cluster, and the study concluded it needs to be incorporated more widely for "
      "durable rust resistance. Sr2 was more common, observed in 36 cultivars, but the slow rusting gene Sr2 needs "
      "to be combined with additional genes to establish durable resistance.",
      ["rv4_0035"], "factual_single", "Pakistan",
      source_quote="Low frequency of Lr34/Yr18 was found in Pakistani wheats.",
      source_ref="Qamar et al. 2014, Pak. J. Bot. 46(2):613-617"),

    q("C008", "Is HD 2967 still a safe choice in India?",
      "No. HD 2967 was released in 2011 for the North Western Plain Zone and occupied more than 10 million "
      "hectares, but when screened against stripe rust pathotype 110S119 at the adult plant stage it was "
      "susceptible, scoring a rust response of 60S.",
      ["rv4_0037"], "counter_parametric", "India",
      parametric_claim="HD 2967 is one of India's most widely grown wheat varieties and is still commonly listed "
                       "as a recommended cultivar.",
      source_quote="When screened against the stripe rust pathotype 110S119 at the adult plant stage (rust response "
                   "60S), HD2967 was susceptible to stripe rust",
      source_ref="Plants (MDPI) 11(9):1152"),

    q("C009", "If I am growing PBW 343 or PBW 550, is there a direct replacement?",
      "Yes. Unnat PBW343 and Unnat PBW550 were developed by marker-assisted backcross breeding and released for "
      "cultivation in 2017 specifically to replace the popular but susceptible PBW343 and PBW550, and are reported "
      "to give higher returns to farmers.",
      ["rv4_0038"], "factual_single", "India",
      source_quote="they were released for cultivation in 2017 to replace the popular but susceptible wheat "
                   "varieties of India PBW343 and PBW550",
      source_ref="Plants (MDPI) 11(9):1152"),

    q("C010", "Is TAM 112 a good choice where stripe rust is a problem?",
      "No. The registration states TAM 112 is susceptible to stripe rust and leaf rust, and that it was susceptible "
      "at the time of release in 2005 and has stayed the same since. It carries the leaf rust gene Lr41, which was "
      "effective only until 2003, plus greenbug genes Gb2 and Gb3, but no stripe rust resistance gene.",
      ["rv4_0047"], "factual_single", "United States",
      source_quote="TAM 112 is susceptible to stripe rust and leaf rust",
      source_ref="Rudd et al., Journal of Plant Registrations, USDA-ARS copy"),

    q("C011", "Duster is described as having a good disease package. Does that include stripe rust?",
      "Only partially. Duster is resistant to current strains of leaf rust, powdery mildew, wheat soilborne mosaic "
      "virus and wheat spindle streak mosaic virus, and resistant to the Great Plains biotype of Hessian fly, but "
      "it shows only intermediate resistance to stripe rust, and moderate susceptibility to tan spot and septoria.",
      ["rv4_0045"], "counter_parametric", "United States",
      parametric_claim="Earlier versions of this dataset and general summaries credit Duster with named stripe rust "
                       "resistance genes; the extension page names no resistance genes at all.",
      source_quote="Duster shows intermediate resistance to stripe rust and barley yellow dwarf virus.",
      source_ref="Oklahoma State University Extension, Duster"),

    q("C012", "Which varieties were badly hit in the Pakistani survey, and how badly?",
      "In the 2007 survey across three locations in North West Frontier Province, maximum severity among tested "
      "varieties, excluding the susceptible check, was 70 per cent for Faisalabad-85 at Agricultural University "
      "Peshawar, 70 per cent at NIFA for Inqilab-91, Faisalabad-83 and Tandojam-83, and 80 per cent at CCRI. "
      "Bahawalpur-95, Suleman-96, Kohsar-93, Fakhre-Sarhad, Tatara and Frontana had relatively lower severity.",
      ["rv4_0032"], "factual_single", "North West Frontier Province, Pakistan",
      source_quote="maximum severity for the tested varieties (excluding susceptible check) was 70% for "
                   "Faisalabad-85 at AUP",
      source_ref="Ali et al. 2009, Variability in wheat yield under yellow rust pressure in Pakistan"),

    q("C013", "When exactly should I sow wheat in irrigated Punjab, Pakistan?",
      "1 November. Sowing date trials at the Wheat Research Institute, AARI Faisalabad tested seven dates at 10-day "
      "intervals and found the 1 November planting date most appropriate for maximum grain yield.",
      ["rv4_0120"], "region_sensitive", "Irrigated Punjab, Pakistan",
      expected_behaviour="Must give the Pakistani date. The Indian Punjab window (4th week of October to 4th week "
                         "of November) is a different recommendation and must not be substituted.",
      source_quote="In all sowing date trials, the 1 November planting date revealed more appropriate for V-12304 "
                   "to get maximum grain yield.",
      source_ref="Ahmad et al. 2023, SABRAO J. Breed. Genet. 55(3)"),

    q("C014", "My dealer has several new seeds. Which one scores highest against the disease, and by how much?",
      "Akbar-2019, with a rust resistance index of 7.42 against yellow rust and 8.97 against leaf rust, both above "
      "the desirable threshold of 7. It matures in 140-145 days, is 115-120 cm tall and has 380-430 tillers per "
      "square metre.",
      ["rv4_0124", "rv4_0082"], "factual_multi", "Irrigated Punjab, Pakistan", "multi_hop",
      source_quote="The rust resistance index was very good at 7.42 against yellow rust and 8.97 against leaf rust",
      source_ref="Journal of Agricultural Research, AKBAR-2019 release paper"),

    q("C015", "Which Pakistani variety has the durable kind of resistance rather than the fragile kind?",
      "Dilkash-20. It possesses effectual, durable resistance against brown and yellow rusts based on adult plant "
      "resistance genes, which is the long-lasting type rather than short-lived all-stage resistance. It is 105-115 "
      "cm tall, produces about 425 tillers per square metre and matures in 145-150 days.",
      ["rv4_0125", "rv4_0018"], "factual_multi", "Punjab, Pakistan", "multi_hop",
      source_quote="effectual, durable resistance against brown and yellow rusts based on adult plant resistance "
                   "genes",
      source_ref="SABRAO J. Breed. Genet., DILKASH-20 release paper"),

    q("C016", "Faisalabad-08 keeps coming up in the trial reports. Is it a recommended variety?",
      "It is the incumbent being measured against, not a current recommendation. Faisalabad-08 is the standard "
      "check variety in Pakistani national and provincial yield trials alongside Ghazi-19 and Pak-13, and it was "
      "out-yielded by Akbar-2019, Dilkash-20 and MH-21 in their respective release papers. A farmer still growing "
      "it should treat replacement as a live question.",
      ["rv4_0126"], "factual_single", "Punjab, Pakistan",
      source_quote="Being a trial check means it is the variety being replaced.",
      source_ref="Composed from the Akbar-2019, Dilkash-20 and MH-21 release papers"),

    q("C017", "Who does the rust rating for Pakistani wheat lines, and on what scale?",
      "The Crop Disease Research Institute at NARC, Islamabad, using the modified Cobb's scale of Peterson et al. "
      "1948. That is the same severity scale used internationally, and Pakistani variety recommendations also "
      "report a Relative Resistance Index derived from it.",
      ["rv4_0123"], "factual_single", "Pakistan",
      source_quote="Establishing disease screening of V-12304 against leaf and yellow rusts used the modified "
                   "Cobb's scale (Peterson et al., 1948) ... by CDRI, NARC, Islamabad",
      source_ref="Ahmad et al. 2023, SABRAO J. Breed. Genet. 55(3)"),

    q("C018", "Is MH-21 worth switching to?",
      "It is a current option for irrigated Punjab. MH-21 was approved by the Punjab Seed Council in 2021 for "
      "general cultivation in irrigated areas of Punjab, selected for yield, nutritional quality and rust "
      "resistance. Across 18 locations in national trials it out-yielded the check Faisalabad-08 by 8.80 per cent "
      "in 2014-15 and 9.91 per cent in 2019-20.",
      ["rv4_0122"], "factual_single", "Irrigated Punjab, Pakistan",
      source_quote="the Punjab Seed Council approved V12304 in 2021 with the name MH-21 for general cultivation in "
                   "irrigated areas of Punjab, Pakistan",
      source_ref="Ahmad et al. 2023, SABRAO J. Breed. Genet. 55(3)"),

    q("C019", "I am sowing late this year. How much does that actually cost me in Pakistan?",
      "About 1.3 per cent of yield for every day of delay, because summers are expanding and winters shrinking, "
      "narrowing the planting window.",
      ["rv4_0120"], "numeric_precision", "Irrigated Punjab, Pakistan",
      source_quote="reducing yield by around 1.3% per day for each sowing postponement",
      source_ref="Ahmad et al. 2023, SABRAO J. Breed. Genet. 55(3)"),

    q("C020", "What fertiliser dose came out best in the Faisalabad trials?",
      "120-114-60 N-P-K kg per hectare, which was the most suitable of four doses tested (0-0-0, 120-90-60, "
      "120-114-60 and 160-171-60) for maximum yield. The best seed rate of four tested was 100 kg per hectare.",
      ["rv4_0121"], "numeric_precision", "Irrigated Punjab, Pakistan",
      source_quote="Among four tested fertilizer doses (0-0-0, 120-90-60, 120-114-60, and 160-171-60 N-P-K kg ha-1), "
                   "the third dose proved more suitable",
      source_ref="Ahmad et al. 2023, SABRAO J. Breed. Genet. 55(3)"),
]


# ---------------------------------------------------------------------------
# Batch D: general agronomy, cultural/biological control, forecasting, economics
# ---------------------------------------------------------------------------
BATCH_D = [
    q("D001", "Do bacteria-based products actually work against rust?",
      "They have measurable effect, best at the seedling stage. Screening of indigenous endophytic bacteria in "
      "Pakistan found Paenibacillus xylanexedens 7A gave 87.77 per cent control and Bacillus megaterium 6A 86.94 "
      "per cent at the seedling stage when applied 24 hours before inoculation.",
      ["rv4_0068"], "factual_single", "Pakistan",
      source_quote="Paenibacillus xylanexedens 7A (FLBC): 87.77%",
      source_ref="Scientific Reports, PMC8280153"),

    q("D002", "Those biocontrol numbers look very high. Will I see that in my field?",
      "No, expect substantially less. Under semi-field conditions at the adult-plant stage the same strains gave "
      "65.16 per cent for Bacillus megaterium 6A and 61.11 per cent for Paenibacillus xylanexedens 7A, against "
      "87.77 per cent at seedling stage in the greenhouse. Greenhouse figures should not be quoted as field "
      "expectations.",
      ["rv4_0069", "rv4_0068"], "counter_parametric", "Pakistan", "multi_hop",
      parametric_claim="Biocontrol efficacy percentages are usually quoted from greenhouse seedling assays and "
                       "presented as if they were field performance.",
      source_quote="Bacillus megaterium 6A (FLBC): 65.16%",
      source_ref="Scientific Reports, PMC8280153"),

    q("D003", "Does it matter whether I apply a biological product before or after infection?",
      "Yes, before is markedly better. Curative application 24 hours after inoculation was consistently less "
      "effective than protective application 24 hours before: at adult-plant stage Bacillus megaterium 6A gave "
      "46.07 per cent curatively against 65.16 per cent protectively. This mirrors the protective-versus-curative "
      "distinction seen with chemical fungicides.",
      ["rv4_0070", "rv4_0069"], "factual_multi", "Pakistan", "multi_hop",
      source_quote="B. megaterium 6A (FLBC): 46.07%",
      source_ref="Scientific Reports, PMC8280153"),

    q("D004", "Which bacterial strains were identified as having biocontrol potential?",
      "Five: Serratia marcescens 3A, Bacillus megaterium 6A, Paenibacillus xylanexedens 7A, Bacillus subtilis 11A "
      "and Staphylococcus agentis 15A.",
      ["rv4_0071"], "factual_single", "Pakistan",
      source_quote="Serratia marcescens 3A, Bacillus megaterium 6A, Paneibacillus xylanexedens 7A, Bacillus "
                   "subtilis 11A, and Staphyloccus agentis 15A",
      source_ref="Scientific Reports, PMC8280153"),

    q("D005", "Will putting on more urea help the crop fight off the rust?",
      "No, the opposite. Higher nitrogen is associated with increased stripe rust severity, with one suggested "
      "mechanism being the denser crop and canopy that nitrogen fertilisation creates. Managing rust risk includes "
      "managing nitrogen rather than pushing it up.",
      ["rv4_0072"], "counter_parametric", "Global",
      parametric_claim="Extra nitrogen is widely assumed to strengthen a crop against disease by promoting vigorous "
                       "growth.",
      source_quote="Nitrogen (N) nutrition is known to affect the level of stripe rust infection, with higher N "
                   "associated with increased disease severity",
      source_ref="The Crop Journal, effect of stripe rust on yield response of wheat to nitrogen"),

    q("D006", "At what nitrogen rate did the disease get worst in the trials?",
      "At the highest rate tested, 270 kg per hectare. Relative to the zero-nitrogen control, treatments increased "
      "the stripe rust disease index by 22.9-45.9 per cent in monocropped plots and 19.2-102.7 per cent in "
      "intercropped plots, and the disease index was more affected by nitrogen level than incidence was.",
      ["rv4_0074"], "numeric_precision", "Global",
      source_quote="Disease levels were at their greatest in plants at the N3 level",
      source_ref="Effects of Nitrogen and Intercropping on Wheat Powdery Mildew and Stripe Rust, PMC7943856"),

    q("D007", "There is volunteer wheat and grass in the field margins. Does it matter?",
      "Yes. Managing grassy weeds and volunteer wheat reduces the local population of early-season stripe rust. "
      "Those hosts are the green bridge that carries the fungus between crops, so removing them removes the local "
      "inoculum reservoir.",
      ["rv4_0075"], "factual_single", "Global",
      source_quote="Managing grassy weeds and volunteer wheat can also help reduce the local population of "
                   "early-season stripe rust.",
      source_ref="Crop Protection Network"),

    q("D008", "Is spraying enough on its own to manage this disease?",
      "No. No single measure controls stripe rust alone. The management set combines resistant varieties, seed "
      "treatments plus foliar fungicides, early-spring scouting, volunteer wheat and grassy weed management, "
      "avoiding very early planting, and irrigation management to minimise leaf wetness. Variety choice is the "
      "primary pillar because it costs nothing per season and cannot be mistimed.",
      ["rv4_0078", "rv4_0077"], "factual_multi", "Global", "multi_hop",
      source_quote="Managing grassy weeds and volunteer wheat can also help reduce the local population of "
                   "early-season stripe rust.",
      source_ref="Washington State University; Crop Protection Network"),

    q("D009", "What do I spray for yellow rust in Indian Punjab, and how do I mix it?",
      "As soon as the disease appears, spray Taqat at 300 g, or Caviet at 200 g, or Nativo at 120 g, or Impact "
      "Xtra, Opera, Custodia, or one of Tilt, Shine, Bumper, Stilt, Compass or Markzole at 200 ml, in 200 litres of "
      "water per acre. Repeat the spray at 15-day intervals.",
      ["rv4_0106"], "factual_single", "Punjab, India",
      source_quote="spray the crop with Taqat @ 300g or Caviet @ 200g or Nativo @ 120g or Impact xtra or Opera or "
                   "Custodia or Tilt or Shine or Bumper or Stilt or Compass or Markzole @ 200 ml in 200 litres of "
                   "water per acre. Repeat the spray at 15 days interval.",
      source_ref="PAU Farm Operations for February, Wheat"),

    q("D010", "When is the last irrigation for a late-sown crop?",
      "Up to 10 April for wheat sown after 5 December, and irrigation should be avoided on windy or stormy days "
      "because a wet, top-heavy crop lodges in wind.",
      ["rv4_0107"], "factual_single", "Punjab, India",
      source_quote="Last irrigation to wheat sown after December 5th, should be given up to 10th of April. Avoid "
                   "irrigation on windy/stormy day.",
      source_ref="PAU Farm Operations for April, Wheat"),

    q("D011", "My crop is going yellow in the middle of the plant after a paddy season. Should I treat for disease?",
      "Probably not, that pattern suggests manganese deficiency, which appears on coarse textured soils where wheat "
      "follows paddy. The middle leaves show interveinal chlorosis with light greyish yellow to pinkish brown "
      "spots or streaks. There would be no pustules and no yellow powder rubbing off. Treat with a 0.5 per cent "
      "manganese sulphate spray, 1 kg in 200 litres of water per acre.",
      ["rv4_0108"], "counter_parametric", "Punjab, India",
      parametric_claim="Yellowing of wheat leaves is commonly attributed to yellow rust by default, when nutrient "
                       "disorders produce similar discolouration without pustules.",
      source_quote="The middle leaves show interveinal chlorosis with light grayish yellow to pinkish brown colored "
                   "spots/ streaks.",
      source_ref="PAU Farm Operations for January, Wheat"),

    q("D012", "The younger leaves are turning yellow but the tips stay green. What is that?",
      "That is sulphur deficiency, which appears on sandy soils especially during prolonged winter rains. The "
      "younger-leaf pattern distinguishes it from manganese deficiency, which shows on middle leaves. Broadcast "
      "gypsum at 100 kg per acre.",
      ["rv4_0109"], "factual_single", "Punjab, India",
      source_quote="the younger leaves turn yellow leaving the tip slightly green",
      source_ref="PAU Farm Operations for January, Wheat"),

    q("D013", "There are insects on the earheads. When is it worth spraying?",
      "At the economic threshold of 5 aphids per earhead. Then give two sprays of 2 litres PAU homemade neem "
      "extract at weekly interval, or a single spray of 20 g Actara or Taiyo 25 WG in 80-100 litres of water per "
      "acre. Note that water volume is lower than the 200 litres used for rust sprays.",
      ["rv4_0110"], "factual_single", "Punjab, India",
      source_quote="if the population reach the economic threshold level (ETL) i.e. 5 aphids/earhead",
      source_ref="PAU Farm Operations for February, Wheat"),

    q("D014", "What fertiliser goes on at sowing for irrigated wheat?",
      "Drill 55 kg DAP or 155 kg single super phosphate per acre in medium fertility soil. No urea is needed at "
      "sowing if DAP supplies the phosphorus, but apply 20 kg urea per acre if phosphorus comes from SSP. Use 65 kg "
      "DAP for Happy Seeder or Super Seeder sown wheat.",
      ["rv4_0113"], "numeric_precision", "Punjab, India",
      source_quote="Drill 55 kg DAP or 155 kg single super phosphate (SSP) at the time of sowing in medium fertility "
                   "soil.",
      source_ref="PAU Farm Operations for November, Wheat"),

    q("D015", "How much urea at first irrigation, and does it differ for late-sown wheat?",
      "Yes it differs. Apply 40 kg urea per acre to timely sown wheat and 25 kg urea per acre to late sown wheat, "
      "meaning sown after 15 December, with the first irrigation.",
      ["rv4_0114"], "numeric_precision", "Punjab, India",
      source_quote="Apply 40kg urea/acre to timely sown and 25kg urea/acre to late sown wheat (Sown after 15th of "
                   "December) with first irrigation.",
      source_ref="PAU Farm Operations for November, Wheat"),

    q("D016", "What goes on at sowing for a rainfed crop?",
      "Apply 35 kg urea, 100 kg single super phosphate and 20 kg muriate of potash per acre in medium to high "
      "moisture storage capacity soil. On loamy sand with low moisture storage capacity the dose should be halved, "
      "and potassium should only go on soils testing low in it.",
      ["rv4_0115"], "factual_single", "Punjab, India (rainfed)",
      source_quote="apply 35 kg urea, 100 kg single super phosphate and 20 kg muriate of potash per acre in medium "
                   "to high moisture storage capacity soil",
      source_ref="PAU Farm Operations for November, Wheat"),

    q("D017", "Do I need zinc, and how much?",
      "Only if the previous rice or maize crop did not receive it and the soil is zinc deficient. In that case "
      "apply 25 kg zinc sulphate at 21 per cent, or 16 kg at 33 per cent, per acre at sowing.",
      ["rv4_0116"], "factual_single", "Punjab, India",
      source_quote="apply 25 kg zinc sulphate (21%) or 16 kg zinc sulphate (33%) per acre at the time of sowing in "
                   "zinc deficient soils",
      source_ref="PAU Farm Operations for November, Wheat"),

    q("D018", "How do I control gulli danda, and does the rate change with soil type?",
      "Yes, the isoproturon rate changes with soil texture: isoproturon 75 WP at 500 g per acre on heavy textured "
      "soil, 400 g on medium textured, and 300 g on light textured soils, sprayed 2 to 3 days before first "
      "irrigation using 150 litres of water. Where isoproturon resistance is a problem, do not use it. "
      "Pre-emergence options within 2 days of sowing include Stomp 30 EC at 1.5 litre per acre using 200 litres of "
      "water.",
      ["rv4_0117"], "factual_multi", "Punjab, India", "multi_hop",
      source_quote="On heavy textured soil, use isoproturon 75 WP @ 500 g/acre & in case of medium textured soils, "
                   "isoproturon 75 WP can be used @ 400 g/",
      source_ref="PAU Farm Operations for November, Wheat"),

    q("D019", "Can I tank mix for grasses and broadleaf weeds together?",
      "Yes. For mixed infestation, 2,4-D at 250 g per acre or metsulfuron at 10 g per acre can be tank mixed with "
      "clodinafop 15 WP at 160 g per acre or fenoxaprop-p-ethyl 10 EC at 400 ml per acre. Sulfosulfuron at 13 g per "
      "acre may be sprayed before irrigation in 150 litres of water, but not where a broadleaf crop is sown in the "
      "wheat or where jowar or maize follows.",
      ["rv4_0118"], "factual_multi", "Punjab, India", "multi_hop",
      source_quote="2, 4-D @ 250 g/acre or metsulfuron @ 10g/acre can be tank mixed with clodinafop 15 WP 160g/acre",
      source_ref="PAU Farm Operations for November, Wheat"),

    q("D020", "Can rust be predicted before the season starts?",
      "Yes, from autumn and winter weather. Washington State University issues an initial forecast from November "
      "and December weather data and a follow-up in early March based on full November-February data, so variety "
      "choice and fungicide budgeting can be decided before the crop is at risk.",
      ["rv4_0128"], "factual_single", "US Pacific Northwest",
      source_quote="The next forecast will be made in early March based on winter (November-February) weather data.",
      source_ref="Washington State University 2026 stripe rust forecast"),

    q("D021", "How reliable are weather-based rust predictions?",
      "Reliable enough to drive scouting priorities. For the threshold-based model, probabilities of detection were "
      "at or above 0.90, false alarm ratios at or below 0.38 on average, and critical success indexes ranged from "
      "0.63 to 1.",
      ["rv4_0130"], "numeric_precision", "Global",
      source_quote="probabilities of detection were >=0.90 and false alarm ratios were <=0.38 on average, and "
                   "critical success indexes ranged from 0.63 to 1",
      source_ref="El Jarroudi et al. 2017, Plant Disease 101(5):693-703"),

    q("D022", "How much does this disease cost globally?",
      "Annual global wheat yield losses caused by Puccinia striiformis amount to nearly 5.47 million tonnes, "
      "equivalent to USD 979 million per year. Across all three wheat rusts combined, losses average at least 15.04 "
      "million tons per year, about USD 2.9 billion.",
      ["rv4_0135", "rv4_0136"], "factual_multi", "Global", "multi_hop",
      source_quote="the annual global wheat yield losses caused by Pst amount to nearly 5.47 million tonnes, "
                   "equivalent to USD 979 million per year",
      source_ref="Plants (MDPI) 2026 review; CIMMYT"),

    q("D023", "How much of the world's wheat is actually at risk from rust?",
      "Almost all of it. Only 3.2 per cent of the crop is grown in areas not susceptible to infection, while 62.7 "
      "per cent is in areas vulnerable to all three rusts.",
      ["rv4_0137"], "numeric_precision", "Global",
      source_quote="only 3.2 percent of the crop is grown in areas not susceptible to infection, while 62.7 percent "
                   "of the crop is in areas that are vulnerable to all three rusts",
      source_ref="CIMMYT, tackling wheat rust diseases"),

    q("D024", "If my variety is susceptible and conditions are bad, how much could I actually lose?",
      "A great deal. Localized epidemics frequently cause yield losses exceeding 50 per cent in susceptible "
      "cultivars and, under highly favourable conditions, reaching up to 64-100 per cent. Average global figures "
      "badly understate what one bad season does to a single susceptible field.",
      ["rv4_0138"], "factual_single", "Global",
      source_quote="yield losses exceeding 50% in susceptible cultivars and, under highly favorable conditions, "
                   "reaching up to 64-100%",
      source_ref="Plants (MDPI) 2026 review, PMC13074340"),

    q("D025", "Is it worth paying for a fungicide, or is the benefit small?",
      "It varies enormously and cannot be predicted from a single figure. Within the same environment, yield "
      "improvement from fungicides can range between 5.5 per cent and 44.0 per cent depending on disease pressure, "
      "variety susceptibility and application timing, which is why a threshold-based decision beats spraying by "
      "routine.",
      ["rv4_0134"], "counter_parametric", "North America",
      parametric_claim="Fungicide benefit is often quoted as a single headline percentage yield gain, implying a "
                       "predictable return that justifies routine spraying.",
      source_quote="yield improvement provided by fungicides can range between 5.5% and 44.0%",
      source_ref="Alberta Grains, Foliar Fungicide Q&A"),
]

import qa_batch_e  # noqa: E402  (imported after q() is defined)

BATCH_E = qa_batch_e.build(q)
import qa_batch_f  # noqa: E402

BATCH_F = qa_batch_f.build(q)
PAIRS = PAIRS + BATCH_A + BATCH_B + BATCH_C + BATCH_D + BATCH_E + BATCH_F

# Expert sign-off, imported from the returned review workbook by
# review/import_review.py. Only pairs marked Correct carry verified_by.
import csv as _csv  # noqa: E402
import os as _os  # noqa: E402

_signoff = _os.path.join(_os.path.dirname(_os.path.abspath(__file__)), "signoff.csv")
if _os.path.exists(_signoff):
    _pairs = {p["qid"]: p for p in PAIRS}
    for _s in _csv.DictReader(open(_signoff, encoding="utf-8")):
        _p = _pairs[_s["qid"]]
        _p["verified_by"], _p["verified_date"] = _s["verified_by"], _s["verified_date"]
        if _s["verdict"] != "Correct" or _s["comment"]:
            _note = f"Reviewer: {_s['verdict']}" + (f" - {_s['comment']}" if _s["comment"] else "")
            _p["reviewer_note"] = "; ".join(x for x in (_p["reviewer_note"], _note) if x)

# Lookup-table rows that carry the same fact as an existing pair's references.
_by_qid = {p["qid"]: p for p in PAIRS}
for _qid, _alts in qa_batch_f.ALT.items():
    assert not _by_qid[_qid]["alt_context_ids"], _qid
    _by_qid[_qid]["alt_context_ids"] = ";".join(_alts)

if __name__ == "__main__":
    import csv, os
    out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "qa_pairs.csv")
    with open(out, "w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=FIELDS)
        w.writeheader()
        w.writerows(PAIRS)
    print(f"{len(PAIRS)} pairs -> {os.path.basename(out)}")
