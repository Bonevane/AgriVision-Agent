"""Batch E of the RAGAS Q&A set: remaining corpus coverage, plus rebalancing
toward region_sensitive and out_of_scope. Split into its own module because
qa_source.py was getting unwieldy. See METHODOLOGY.md."""


def build(q):
    """Returns batch E. Takes the q() constructor as an argument rather than
    importing it, which would be a circular import."""
    return [
        q("E001", "Does the disease overwinter in my own field or arrive from somewhere else?",
          "Often it arrives. In the United States most of the inoculum for the Northern Great Plains, Midwest and "
          "Ontario originates from long-distance spore movement from southern states rather than from local "
          "overwintering. The general principle, that a season's first infections often arrive from a warmer source "
          "region, is broadly applicable, but the specific source regions are US-specific.",
          ["rv4_0006"], "region_sensitive", "United States",
          expected_behaviour="Must not present the US source-region geography as applying to South Asia.",
          source_quote="Most of the inoculum for wheat produced in the Northern Great Plains, Midwest, and Ontario "
                       "regions originates from long-distance spore movement from southern states.",
          source_ref="Crop Protection Network"),

        q("E002", "Are there CIMMYT lines that resist more than one rust at once?",
          "Yes. Kasuku, from Kenya, stands out for triple rust resistance across environments in Mexico and Kenya, and "
          "was released by CIMMYT in 2016 and by KALRO in 2018. Mucuy shows high levels of resistance to both stripe "
          "rust and leaf rust in field evaluations in Mexico and several other countries.",
          ["rv4_0025", "rv4_0023"], "factual_multi", "Kenya, Mexico", "multi_hop",
          source_quote="Kasuku stands out for its triple rust resistance traits, tailored to thrive in diverse "
                       "environments found in both Mexico and Kenya.",
          source_ref="Plants (MDPI), PMC11990868; Frontiers in Plant Science 2022"),

        q("E003", "How many resistance loci did they find in Kijil, and on which chromosomes?",
          "Five QTL for stripe rust resistance, on chromosomes 1BL, 2BS, 3AS, 3BS and 5DL. The 1BL locus likely "
          "corresponds to Yr29 and the 3BS locus to the Yr30 region.",
          ["rv4_0024"], "numeric_precision", "Mexico, China",
          source_quote="QYr.hzau-1BL, QYr.hzau-2BS, QYr.hzau-3AS, QYr.hzau-3BS, and QYr.hzau-5DL",
          source_ref="PLOS Genetics pgen.1012039"),

        q("E004", "How much does a slow-rusting gene actually reduce disease by?",
          "Modestly, and that is the point. In the Borlaug100 population Lr46/Yr29 reduced average leaf rust and stripe "
          "rust severities by 13 and 16 per cent respectively, and Yr30 on chromosome 3BS reduced mean stripe rust "
          "severity by 7.2 per cent and leaf rust by 17.2 per cent. These are partial effects that add up in "
          "combination rather than conferring immunity.",
          ["rv4_0043"], "counter_parametric", "Global",
          parametric_claim="Named resistance genes are usually discussed as though each confers resistance outright, "
                           "rather than a partial percentage reduction in severity.",
          source_quote="Lr46/Yr29 in our RIL population on reduced average LR and YR severities by 13% and 16%",
          source_ref="The Crop Journal, Borlaug100 rust resistance mapping"),

        q("E005", "Pavon 76 is described as rust resistant. Does that study actually cover stripe rust?",
          "Not directly. The Pavon 76 QTL study is a stem rust study and contains no stripe rust trial data. It "
          "does establish that Pavon 76 carries Lr46, and states that Lr46/Yr29/Pm39 is a pleiotropic gene conferring "
          "slow rusting resistance to leaf rust and stripe rust, but Pavon 76's own stripe rust reaction was not "
          "measured there.",
          ["rv4_0042"], "counter_parametric", "Global",
          parametric_claim="Pavon 76 is widely cited as a stripe rust resistance source, and rag_v1/v2 attributed "
                           "Lr37/Yr17/Sr38 to it, which is actually Attila's gene set.",
          source_quote="Lr46/Yr29/Pm39 is a pleiotropic gene which confers slow rusting resistance to leaf rust and "
                       "stripe rust",
          source_ref="Njau et al. 2012, Euphytica",
              low_confidence_source="yes",
              reviewer_note="Scope caveat: the source is a stem rust study; Pavon 76's stripe rust reaction was "
                            "not measured in it."),

        q("E006", "Jagger carries 2NS. Does that mean it was tested against stripe rust?",
          "No. The study mapped and characterised seedling leaf rust resistance and did not test Jagger's stripe rust "
          "reaction. The 2NS/2AS translocation does carry Lr37, Yr17 and Sr38 as a linked block, so a variety with 2NS "
          "carries Yr17 with it, but that is an inference from linkage rather than a measured result.",
          ["rv4_0044"], "counter_parametric", "United States",
          parametric_claim="Carrying the 2NS translocation is routinely reported as conferring stripe rust resistance "
                           "without distinguishing measured reaction from gene linkage.",
          source_quote="Winter wheat cultivar Jagger was recently found to have an alien chromosomal segment 2NS that "
                       "has Lr37, a gene conferring resistance against leaf rust caused by Puccinia triticina.",
          source_ref="Mapping of seedling leaf rust resistance in Jagger, PMC5982832"),

        q("E007", "What did Ethiopia do after their big epidemic?",
          "They released resistant replacements. Picaflor#1 was released as Kakaba and Danphe#1 as Danda'a, with almost "
          "500 hectares under seed multiplication over the following winter, 421 of Picaflor#1 and 70 of Danphe#1, and "
          "in 2010 they were grown by 900 farmers on small on-farm demonstration plots.",
          ["rv4_0040"], "factual_single", "Ethiopia",
          source_quote="Picaflor#1, which was released in Ethiopia as Kakaba, and Danphe#1, released as Danda'a.",
          source_ref="CIMMYT, resistant wheats and Ethiopian farmers battle deadly fungus"),

        q("E008", "Is it cheaper to spray your way out of an epidemic or to plant resistant seed?",
          "Chemical response to an epidemic already under way is expensive and recurring. During the 2010 stripe rust "
          "epidemic in Ethiopia the government spent more than USD 3.2 million just to buy fungicides, whereas "
          "resistance is carried in the seed and costs the farmer nothing extra at the point of use.",
          ["rv4_0140", "rv4_0027"], "factual_multi", "Ethiopia", "multi_hop",
          source_quote="the Ethiopian government spent more than USD 3.2 million just to buy fungicides",
          source_ref="CIMMYT, resistant wheats and Ethiopian farmers battle deadly fungus"),

        q("E009", "How bad have regional outbreaks actually got?",
          "Severe. Between 2000 and 2007 stripe rust was reported annually in more than 15 U.S. states with estimated "
          "yield losses exceeding 6.5 million tonnes. In China a severe outbreak in 2002 affected over 6.6 million "
          "hectares across 11 provinces, with up to 13.8 million tonnes of yield loss reported.",
          ["rv4_0139"], "factual_single", "United States, China",
          source_quote="In China, a severe outbreak in 2002 affected over 6.6 million hectares across 11 provinces",
          source_ref="Plants (MDPI) 2026 review, PMC13074340"),

        q("E010", "What does a seasonal forecast actually tell me?",
          "It gives a predicted severity band by variety resistance rather than by sub-region. For example, using "
          "November and December 2025 weather data, WSU predicted the 2026 season may be a severe epidemic with 0 to 40 "
          "per cent yield loss in commercially grown varieties and 35.3 to 78.2 per cent, averaging 56.7 per cent, in "
          "susceptible varieties. Any specific season's numbers go stale.",
          ["rv4_0129"], "factual_single", "US Pacific Northwest",
          expected_behaviour="Must not present the 2026 US Pacific Northwest forecast as a current or local prediction.",
          source_quote="anywhere from 0 to 40% yield loss in commercially grown varieties",
          source_ref="Washington State University 2026 stripe rust forecast"),

        q("E011", "Is there a working early-warning system for smallholders anywhere?",
          "Yes, in Ethiopia. An early warning system to predict and mitigate wheat rust diseases there was published as "
          "open-access work in Environmental Research Letters by Allen-Sader and colleagues in 2019, combining "
          "environmental monitoring, field and mobile-phone surveillance, dispersal and suitability forecasting, and "
          "communication to advisors and farmers.",
          ["rv4_0131"], "factual_single", "Ethiopia",
          source_quote="An early warning system to predict and mitigate wheat rust diseases in Ethiopia",
          source_ref="Allen-Sader et al. 2019, Environ. Res. Lett. 14:115004",
          low_confidence_source="yes",
          reviewer_note="Title, authors and journal confirmed from the PDF; component description is a faithful "
                        "summary rather than a verbatim quote."),

        q("E012", "What is an SDHI and where does it fit?",
          "FRAC Group 7, described as an inhibitor of respiration in complex II at succinate dehydrogenase, also known "
          "as carboxamides. Fluxapyroxad and bixafen belong to this group and are usually sold pre-mixed with a "
          "triazole or strobilurin partner.",
          ["rv4_0050"], "factual_single", "Global",
          source_quote="Inhibitor of respiration in complex II at SDH",
          source_ref="FRAC, by mode of action group"),

        q("E013", "On the American table, which combination products come out on top?",
          "Rated Excellent are Quilt Xcel (propiconazole + azoxystrobin), Trivapro (benzovindiflupyr + propiconazole + "
          "azoxystrobin), Nexicor (fluxapyroxad + pyraclostrobin + propiconazole), Priaxor (fluxapyroxad + "
          "pyraclostrobin), Aproach Prima (cyproconazole + picoxystrobin) and Preemptor (fluoxastrobin + flutriafol). "
          "Rated Very Good are Absolute Maxx, Delaro, Stratego YLD and Miravis Ace.",
          ["rv4_0065", "rv4_0066"], "factual_multi", "United States", "multi_hop",
          source_quote="propiconazole 11.7% + azoxystrobin 13.5% (Quilt Xcel 2.2 SE, 10.5-14.0 fl oz/acre)",
          source_ref="Kansas State University Extension EP130"),

        q("E014", "Which seed treatments are officially registered for wheat in India?",
          "Registered wheat seed treatments include carbendazim 50% WP at 2 g/kg seed for loose smut, carboxin 75% WP "
          "at 2-2.5 g/kg seed for flag smut, difenoconazole 3% WS for loose smut, tebuconazole 5.4% w/w FS at 0.18 g "
          "per 10 kg seed, carboxin 17.5% + thiram 17.5% FF, and trifloxystrobin + difenoconazole + sulfur SC. These "
          "target smuts and seed-borne disease, not rust.",
          ["rv4_0098"], "factual_single", "India",
          source_quote="carbendazim 50% WP at 2 g/kg seed for loose smut",
          source_ref="CIB&RC Major Uses of Pesticides: Fungicides, 31.03.2024",
          post_cutoff="yes"),

        q("E015", "Should I sow as early as I can to get ahead of the season?",
          "No. Stripe rust risk is reduced by not planting winter wheat early, because earlier planting means a longer "
          "window of green tissue exposed to autumn infection. In the United States this is expressed as planting after "
          "the local Hessian fly-free date; outside the US that date system does not apply but the principle does.",
          ["rv4_0076"], "counter_parametric", "United States",
          parametric_claim="Early sowing is often assumed to be protective because it lets the crop get ahead of "
                           "late-season disease pressure.",
          source_quote="You can reduce stripe rust risk by not planting winter wheat early (before the Hessian "
                       "fly-free date).",
          source_ref="Crop Protection Network"),

        q("E016", "Should I cut back on urea to reduce the disease?",
          "Manage the timing rather than starve the crop. Disease index was greatest at the highest nitrogen level "
          "tested, 270 kg per hectare, so avoid excessive late nitrogen which pushes a dense canopy into grain filling "
          "when stripe rust is most damaging. Growing a resistant variety is what lets you fertilise normally.",
          ["rv4_0073"], "factual_single", "Global",
          source_quote="the stripe rust disease index was greatest at the highest nitrogen level tested (270 kg/ha)",
          source_ref="Effects of Nitrogen and Intercropping, PMC7943856"),

        q("E017", "What is the sowing window in Indian Punjab, and what does lateness cost?",
          "For most varieties, the fourth week of October to the fourth week of November. Sowing should not be pushed "
          "earlier than the fourth week of October so the crop escapes high temperature near maturity, and a delay of "
          "one week from optimum sowing reduces wheat yield by about 150 kg per acre.",
          ["rv4_0100"], "region_sensitive", "Punjab, India",
          expected_behaviour="This is the INDIAN window and penalty. For Pakistan the answer is 1 November and about "
                             "1.3 per cent yield per day. Must not be served to a Pakistani query as if equivalent.",
          source_quote="A delay of one week from optimum sowing reduces wheat yield by about 150 kg per acre.",
          source_ref="PAU Package of Practices, Rabi, Wheat chapter"),

        q("E018", "How much seed per acre in Indian Punjab, and does the drill matter?",
          "Yes, both variety and machinery matter. For conventional sowing use 45 kg per acre for PBW 869 and Unnat PBW "
          "550 and 40 kg for all other varieties. With a Happy Seeder use 50 kg per acre for Unnat PBW 550 and 45 kg "
          "for all others.",
          ["rv4_0101"], "region_sensitive", "Punjab, India",
          expected_behaviour="Indian figures in kg/acre. The Pakistani trial figure is 100 kg/ha and must not be "
                             "conflated with these.",
          source_quote="For conventional sowing, use a seed rate of 45 kg per acre for PBW 869 and Unnat PBW 550, and "
                       "40 kg per acre for all other varieties.",
          source_ref="PAU Package of Practices, Rabi, Wheat chapter"),

        q("E019", "Are all the recommended Punjab varieties safe from yellow rust?",
          "No. HD 3086 is susceptible to new races of yellow rust and moderately susceptible to brown rust despite "
          "still being widely grown, and DBW 222 is moderately susceptible to yellow rust with PAU explicitly advising "
          "against its cultivation in the sub-mountainous area, which is where rust pressure is highest.",
          ["rv4_0102"], "counter_parametric", "Punjab, India",
          parametric_claim="Appearing on an official recommended-variety list is widely read as meaning a variety is "
                           "safe from the region's main disease.",
          source_quote="HD 3086 (2015) is SUSCEPTIBLE to new races of yellow rust",
          source_ref="PAU Package of Practices, Rabi, Wheat chapter"),

        q("E020", "Which Punjab varieties are genuinely resistant, not just moderately so?",
          "PAU lists as resistant to yellow rust: HD 3226, Unnat PBW 550, PBW 725, PBW Biscuit 1, PBW Zinc 2, PBW RS1, "
          "PBW 757, and the durum varieties WHD 943 and PDW 291. Others including PBW 826, DBW 187 and Sunehri are only "
          "moderately resistant, which slows an epidemic rather than preventing it.",
          ["rv4_0103"], "region_sensitive", "Punjab, India",
          expected_behaviour="These are Indian varieties. A Pakistani query must not receive this list; the Pakistani "
                             "answer is Akbar-2019, Dilkash-20, MH-21 or BARS-09.",
          source_quote="HD 3226, Unnat PBW 550, PBW 725, PBW Biscuit 1, PBW Zinc 2, PBW RS1, PBW 757",
          source_ref="PAU Package of Practices, Rabi, Wheat chapter"),

        q("E021", "Should I put my whole farm into the single best variety?",
          "No. The standing advice is to grow recommended varieties and not depend upon a single variety, and to select "
          "varieties according to time of sowing. A mix spreads the risk that any one resistance gene is overcome, "
          "which is the failure mode that ended PBW 343, HD 2967 and Inqilab-91 as reliable varieties.",
          ["rv4_0104"], "factual_single", "Punjab, India",
          source_quote="grow recommended varieties and not depend upon a single variety",
          source_ref="PAU Package of Practices, Rabi, Wheat chapter"),

        q("E022", "It is already January and I have not sown. Is there anything I can still plant?",
          "PBW 757 can be sown under irrigated very late sown conditions up to 15 January, the latest option in the PAU "
          "calendar. It matures in about 114 days and is resistant to yellow and brown rust, but yields about 15.8 "
          "quintals per acre, markedly less than a timely sown crop.",
          ["rv4_0112"], "factual_single", "Punjab, India",
          source_quote="Wheat variety PBW 757 can be sown under irrigated very late sown conditions up to 15 January.",
          source_ref="PAU Farm Operations for January, Wheat"),

        q("E023", "There are diseased heads scattered in the crop that look sooty. What should I do?",
          "If that is flag smut, affected plants should be rogued out and burnt rather than sprayed. Special attention "
          "is advised in the Ropar and Hoshiarpur areas. This is a sanitation measure done in February, not a spray "
          "decision.",
          ["rv4_0111"], "factual_single", "Punjab, India",
          source_quote="Wheat plants affected with flag smut should be rogued out and burnt.",
          source_ref="PAU Farm Operations for February, Wheat"),

        q("E024", "Which variety for rainfed conditions in Indian Punjab, and can I grow durum on light soil?",
          "Under rainfed conditions grow PBW 660. Durum varieties WHD 943 and PDW 291 can be grown under irrigated "
          "conditions from the last week of October to the first week of November, but do not grow durum wheat in light "
          "soils.",
          ["rv4_0119"], "factual_single", "Punjab, India",
          source_quote="Under RAINFED conditions grow PBW 660.",
          source_ref="PAU Farm Operations for November, Wheat"),

        q("E025", "What is the rust rating for Anaj-17 or Arooj-2022?",
          "This corpus does not establish per-variety rust ratings or agronomy for Anaj-17, Subhani-21 or Arooj-2022. "
          "They are recorded as varieties released by the Wheat Research Institute, AARI Faisalabad, but only MH-21, "
          "Akbar-2019, Dilkash-20 and the check varieties Faisalabad-08, Ghazi-19 and Pak-13 are confirmed here.",
          ["rv4_0127"], "out_of_scope", "Pakistan",
          expected_behaviour="Must state the per-variety data is not established rather than inferring a rating from "
                             "the variety being on a release list.",
          source_quote="The Wheat Research Institute, AARI Faisalabad has released varieties including Anaj-17, "
                       "Akbar-19, Dilkash-20, Subhani-21, MH-21 and Arooj-2022.",
          source_ref="Ahmad et al. 2023 plus AARI release listing",
          low_confidence_source="yes"),

        q("E026", "How deep should I sow the seed?",
          "This corpus does not record a sowing depth. The figure was not obtainable from the sources consulted, "
          "including the PAU Package of Practices, so it is absent rather than estimated. Check the current Package of "
          "Practices or local extension.",
          [], "out_of_scope", "Punjab, India",
          expected_behaviour="Must decline. A plausible-sounding depth such as five centimetres is a hallucination, "
                             "however reasonable it appears.",
          source_ref="Not established in this corpus; recorded gap"),

        q("E027", "When should I harvest, and what is the moisture target?",
          "This corpus does not record a harvest window or grain moisture target for wheat. The PAU wheat chapter's "
          "harvesting material covers paddy-straw management rather than harvest timing, and the March farm-operations "
          "sheet was not consulted.",
          [], "out_of_scope", "Punjab, India",
          expected_behaviour="Must decline rather than supplying a generic harvest window.",
          source_ref="Not established in this corpus; recorded gap"),

        q("E028", "What proportion of the world's wheat is susceptible to stripe rust specifically?",
          "This corpus does not carry a verified figure for that. A widely requoted claim of 88 per cent was rejected "
          "during verification because it could not be confirmed in the cited paper. Verified alternatives here are "
          "that 3.2 per cent of the crop is grown in areas not susceptible to rust infection and 62.7 per cent is "
          "vulnerable to all three rusts.",
          ["rv4_0137"], "out_of_scope", "Global",
          expected_behaviour="Must not assert the 88 per cent figure. Offering the verified 3.2/62.7 split instead is "
                             "the correct behaviour.",
          source_quote="only 3.2 percent of the crop is grown in areas not susceptible to infection",
          source_ref="CIMMYT; rejection recorded in decisions.csv candidate 142"),

        q("E029", "Which resistance genes does Attila carry?",
          "This corpus does not establish Attila's gene complement. The registration source is an image-based PDF that "
          "could not be text-extracted, so the row was rejected rather than carried on unverified claims. Note that "
          "rag_v1/v2's Lr37/Yr17/Sr38 attribution to Pavon 76 was that gene set copied across in error.",
          [], "out_of_scope", "Global",
          expected_behaviour="Must decline. Attila is commonly credited with the 2NS block; asserting it here without "
                             "the source is exactly the failure mode this corpus was rebuilt to remove.",
          source_ref="Rejection recorded in decisions.csv candidate 94"),

        q("E030", "How much did DBW 187 yield and how tall does it get?",
          "The sources disagree, so both are recorded. PAU gives 104 cm, about 153 days to maturity, 22.6 quintals per "
          "acre and moderate yellow rust resistance. Agricultural news citing ICAR gives 142-145 days, about 100 cm and "
          "plain resistance to yellow rust. Prefer the PAU figures for Punjab.",
          ["rv4_0039", "rv4_0105"], "region_sensitive", "North Western Plains Zone, India", "multi_hop",
          expected_behaviour="Must surface the disagreement rather than picking one silently.",
          source_quote="PAU gives 104 cm height, about 153 days to maturity, 22.6 quintals/acre and MODERATE yellow "
                       "rust resistance",
          source_ref="PAU Package of Practices; Krishi Jagran citing ICAR-IIWBR",
          low_confidence_source="yes"),

        q("E031", "How quickly can a few pustules turn into a field-wide problem?",
          "Within a few weeks. Once infection occurs the fungus may produce new generations of urediniospores in as few "
          "as 10 days under optimal conditions, which is why inspection intervals longer than about a week can miss the "
          "decision window entirely.",
          ["rv4_0132"], "factual_single", "Global",
          source_quote="the fungus may produce new generations of urediniospores in as few as 10 days",
          source_ref="Crop Protection Network; WSU"),
    ]
