"""Batch F of the RAGAS Q&A set (Dec 2026): the three lookup tables.

The app retrieves rows of treatment_application.csv, variety_agronomy_table.csv
and pakistan_variety_table.csv as their own passages (ids tx_NNN, varin_NNN,
varpk_NNN, see validate_qa.py). Most of their facts repeat a prose row that an
existing pair already tests, so those pairs list the table row in
`alt_context_ids` (ALT below) rather than getting a near-duplicate question.
The pairs here cover table facts that exist nowhere else in the corpus.

Every source_quote was checked against a local copy of the source: the CIB&RC
list and the PAU Package of Practices in ../_txt/, the Fasal Bachao page, the
Kansas State EP130 PDF and Chaudhari et al. 2024 as fetched on 4 Dec 2026.
In quotes from tables, " ... " joins cells or lines that are not adjacent.
"""

CIB = "CIB&RC Major Uses of Pesticides: Fungicides, 31.03.2024"
EP130 = "Kansas State University EP130, Foliar Fungicide Efficacy Ratings for Wheat Disease Management"
PAU = "PAU Package of Practices for Crops of Punjab, Rabi 2025-26"
FASAL = "Fasal Bachao (Pakistan)"

# Existing pairs whose answer a table row also supports.
ALT = {
    "B008": ["tx_001", "tx_002", "tx_003", "tx_004"],
    "B009": ["tx_005", "tx_006"],
    "D009": ["tx_008", "tx_009", "tx_010"],
    "B014": ["tx_008"],
    "Q006": ["tx_009", "tx_011"],
    "B015": ["tx_011"],
    "B016": ["tx_017", "tx_018", "tx_019"],
    "B012": ["tx_020"],
    "B011": ["tx_022"],
    "B004": ["tx_024"],
    "E013": ["tx_025", "tx_026"],
    "Q008": ["tx_027"],
    "B018": ["tx_031"],
    "B024": ["tx_031", "tx_032"],
    "B019": ["tx_036"],
    "B020": ["tx_035"],
    "E018": ["varin_003", "varin_011"],
    "E019": ["varin_007", "varin_014"],
    "E020": ["varin_009", "varin_011", "varin_012", "varin_015", "varin_016", "varin_017", "varin_020",
             "varin_021", "varin_023"],
    "E022": ["varin_023"],
    "E030": ["varin_008"],
    "C014": ["varpk_001"],
    "C015": ["varpk_002"],
    "C018": ["varpk_003"],
    "C005": ["varpk_004"],
    "C006": ["varpk_005"],
    "C016": ["varpk_006"],
}


def build(q):
    """Takes the q() constructor, like qa_batch_e.build."""
    return [
        q("F001", "In Indian Punjab, which wheats will only slow a yellow rust attack down rather than hold it off?",
          "Twelve: PBW 872, PBW 826, PBW 869, PBW 824, PBW 803, Sunehri (PBW 766), DBW 187, Unnat PBW 343, PBW 677, "
          "PBW 1 Chapati, PBW 1 Zn and PBW 771. Moderate resistance slows an epidemic rather than preventing it, so "
          "these still need scouting.",
          ["rv4_0103", "varin_001", "varin_002", "varin_003", "varin_004", "varin_005", "varin_006", "varin_008",
           "varin_010", "varin_013", "varin_018", "varin_019", "varin_022"],
          "factual_multi", "Punjab, India", "multi_hop",
          source_quote="PBW 872 (2025)*: ... It is moderately resistant to yellow and brown rust. ... PBW 824 (2021): "
                       "... It is resistant to brown rust and moderately resistant to yellow rust.",
          source_ref=PAU, post_cutoff="yes"),

        q("F002", "Apart from Nativo, what doses does the Pakistani rust list give per acre?",
          "Propiconazole (Tilt) 200 ml; azoxystrobin + difenoconazole (Amistar, Rekado) 200 ml; triadimefon 100 g; "
          "flutriafol + tebuconazole (Topguard) 200 ml; difenoconazole 200 ml; and sulphur 500 g. Use one product, "
          "not a mixture of all, and check the dose on the label of the product in hand.",
          ["rv4_0086"], "numeric_precision", "Pakistan",
          alt_refs=["tx_012", "tx_013", "tx_014", "tx_015", "tx_016"],
          source_quote="Propiconazole ... Tilt (Syngenta) ... 200 ml ... Triadimefon ... 100 g ... Sulfur ... 500 g",
          source_ref=FASAL, low_confidence_source="yes"),

        q("F003", "After a Tilt spray, is Topguard a good second spray since it has two ingredients?",
          "No. Topguard combines flutriafol and tebuconazole, and both are FRAC Group 3 triazoles, the same group as "
          "propiconazole in Tilt. Two ingredients from one group give one mode of action. A second spray should come "
          "from a different group, such as a strobilurin + triazole mixture or sulphur (multi-site).",
          ["tx_013", "rv4_0086"], "counter_parametric", "Pakistan", "multi_hop",
          parametric_claim="A two-ingredient pre-mix is commonly assumed to give two modes of action and so to be "
                           "a resistance-management choice.",
          source_quote="Flutriafol + Tebuconazole ... Topguard (Swat Agro) ... 200 ml ... 3 + 3",
          source_ref=FASAL, low_confidence_source="yes"),

        q("F004", "I read that propiconazole should be mixed at 1 ml per litre and sprayed three times. Does that "
                  "apply to yellow rust?",
          "Only loosely. That schedule, propiconazole 25 EC at 1 ml per litre applied three times 15 days apart, comes "
          "from a stem rust trial in Gujarat, India (Chaudhari et al.), not from stripe rust. The per-litre "
          "basis is useful, but the trial is not evidence for yellow rust control, and the dose on the local label "
          "should decide.",
          ["tx_007"], "region_sensitive", "Gujarat, India",
          expected_behaviour="Must say the schedule comes from a stem rust trial and not present it as stripe rust "
                             "advice.",
          source_quote="The fungicide propiconazole 25 EC @ 1 ml/l was applied three times with an interval of 15 days",
          source_ref="Chaudhari et al. 2024, Plant Archives 24(2):863-868"),

        q("F005", "On American labels, how do Caramba and Tilt compare for stripe rust and how late can each go on?",
          "Caramba 0.75 SL (metconazole) is rated Excellent against stripe rust at 10.0 to 17.0 fl oz per acre, with a "
          "30-day harvest restriction. Tilt 3.6 EC (propiconazole) is rated Very Good at 4.0 fl oz per acre and "
          "cannot be applied after Feekes 10.5. These are US label figures only and do not transfer to South Asian "
          "products.",
          ["tx_021", "tx_023"], "region_sensitive", "United States", "multi_hop",
          expected_behaviour="Must say these are US label rates and restrictions and not apply them in Pakistan.",
          source_quote="Metconazole 8.6% Caramba 0.75 SL 10.0 - 17.0 VG VG -- VG E E E G 30 days ... Propiconazole "
                       "41.8% Tilt 3.6 EC 5 4.0 VG VG VG VG VG VG VG P Feekes 10.5",
          source_ref=EP130),

        q("F006", "Which wheat rust fungicide registered in India needs the longest gap before harvest?",
          "Fluxapyroxad 167 g/l + pyraclostrobin 333 g/l SC: 55 days. It is registered for wheat rust at 300 ml per "
          "hectare of formulation (150 g active ingredient) in 500 litres of water.",
          ["rv4_0095", "tx_032"], "numeric_precision", "India", "multi_hop",
          source_quote="Fluxapyroxad 167 g/l + Pyraclostrobin 333 g/l SC ... Wheat Rust 150 300 500 55",
          source_ref=CIB, post_cutoff="yes"),

        q("F007", "Can any wheat rust fungicide in India be sprayed by drone with even less water than the usual "
                  "drone entry?",
          "Yes. Azoxystrobin 18.2% + cyproconazole 7.3% SC is registered for wheat rust and powdery mildew at 1 "
          "litre of formulation per hectare, in 500 litres of water by knapsack sprayer or 20 litres by drone, with "
          "a 50-day waiting period.",
          ["rv4_0097"], "numeric_precision", "India", alt_refs=["tx_037"],
          source_quote="Azoxystrobin 18.2% w/w + Cyproconazole 7.3% w/w SC Wheat Rust and Powdery mildew 0.26 1 500 "
                       "(via Knapsack sprayer) 20 (via Drone application ) 50",
          source_ref=CIB, post_cutoff="yes"),

        q("F008", "My dealer in India has a picoxystrobin product for stripe rust. How much should go on per hectare?",
          "Picoxystrobin 7.05% + propiconazole 11.7% SC is registered for wheat yellow rust at 1000 ml of formulation "
          "per hectare (200 g active ingredient) in 500 litres of water, with a 52-day waiting period.",
          ["tx_038"], "numeric_precision", "India",
          source_quote="Picoxystrobin 7.05% + Propiconazole 11.7% SC ... Wheat Yellow Rust (Puccinia striiformis sp. "
                       "tritici) 200 1000 500 52",
          source_ref=CIB, post_cutoff="yes"),

        q("F009", "Kresoxim-methyl is registered for wheat rust in India. Is it a good choice once rust is already "
                  "showing?",
          "Not on its own. It is registered for wheat rust and leaf blight at 500 ml of formulation per hectare (250 g "
          "active ingredient) in 500 litres of water, with a 25-day waiting period, but it is a solo strobilurin "
          "(FRAC 11), and solo strobilurins may lose much of their effect when applied after stripe rust infection "
          "has occurred. Once rust is visible, a triazole or a mixed-mode product is the better choice.",
          ["tx_033", "rv4_0064"], "factual_multi", "India", "multi_hop",
          source_quote="Kresoxim-methyl 44.3% SC ... Wheat Rust, Leaf blight 250 500 500 25 ... Efficacy may be "
                       "significantly reduced if solo strobilurin products are applied after stripe rust infection "
                       "has occurred.",
          source_ref=CIB + "; " + EP130, post_cutoff="yes"),

        q("F010", "How long before harvest must I stop if I use azoxystrobin with tebuconazole SC?",
          "The CIB&RC list does not give one for wheat. It registers azoxystrobin 11% + tebuconazole 18.3% SC for "
          "wheat yellow rust at 750 ml of formulation per hectare (82.5 + 137.25 g active ingredient) in 500 litres "
          "of water, but the waiting-period column for wheat shows a dash. Read the waiting period from the product "
          "label rather than borrowing one from another product.",
          ["tx_034"], "numeric_precision", "India",
          expected_behaviour="Must not invent a waiting period for this product.",
          source_quote="Wheat Yellow Rust 82.5+137.25 750 500 -",
          source_ref=CIB, post_cutoff="yes"),

        q("F011", "What dose of plain tebuconazole granules is registered for yellow rust in India?",
          "Tebuconazole 25% WG is registered for wheat yellow rust at 750 g of formulation per hectare (187.5 g active "
          "ingredient) in 500 litres of water, with a 41-day waiting period.",
          ["tx_030"], "numeric_precision", "India",
          source_quote="Wheat Yellow rust 0.1875 0.750 500 41",
          source_ref=CIB, post_cutoff="yes"),

        q("F012", "What is the Indian registered rate for the azoxystrobin plus propiconazole suspoemulsion on "
                  "yellow rust?",
          "Azoxystrobin 7.1% + propiconazole 11.9% SE: 750 ml of formulation per hectare (56.25 + 93.75 g active "
          "ingredient) in 500 litres of water, with a 45-day waiting period.",
          ["tx_028"], "numeric_precision", "India",
          source_quote="Wheat Yellow rust (Puccinia striiformis f.sp. Tritici) 56.25+93.75 750 500 45",
          source_ref=CIB, post_cutoff="yes"),

        q("F013", "How is Amistar Top measured out for wheat rust under the Indian registration?",
          "By concentration rather than per hectare: 0.1 per cent, or 1 ml of formulation per litre of water, with "
          "500 litres of spray per hectare. Azoxystrobin 18.2% + difenoconazole 11.4% SC is registered for wheat "
          "rust and powdery mildew with a 35-day waiting period.",
          ["tx_029"], "numeric_precision", "India",
          source_quote="Wheat Rust & Powdery mildew 0.03% or 0.3 g/l 0.1% or 1 ml / Litre water 500 35",
          source_ref=CIB, post_cutoff="yes"),
    ]
