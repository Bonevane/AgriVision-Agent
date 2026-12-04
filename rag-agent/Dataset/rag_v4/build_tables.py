"""Builds the three structured lookup tables that sit alongside the prose corpus.

These were originally hand-built one-off, which meant a stray `rm *.csv` wiped
them with no way to regenerate. They are scripted here so the whole dataset is
reproducible from source control.

  treatment_application.csv  - v1's operational schema, verified values only
  variety_agronomy_table.csv - PAU Package of Practices variety table (India)
  pakistan_variety_table.csv - Pakistani released varieties (target region)
"""
import csv
import os

HERE = os.path.dirname(os.path.abspath(__file__))

PK = ("Pakistan Journal of Phytopathology - field evaluation of systemic fungicides against Puccinia striiformis, "
      "Bahauddin Zakariya University Multan (Bahadur Sub Campus Layyah), 2018-19 and 2019-20 | "
      "https://pjp.pakps.com/index.php/PJP/article/view/760")
PAU = ("Punjab Agricultural University advisory, reported by The Tribune (India) | "
       "https://www.tribuneindia.com/news/archive/features/agriculture-department-issues-advisory-to-tackle-yellow-rust-attack-on-wheat-crop-352352")
KSU = ("Kansas State University Extension EP130, Foliar Fungicide Efficacy Ratings for Wheat Disease Management | "
       "https://www.plantpath.k-state.edu/extension/wheat-and-forages/documents/Fungicide-Efficacy-Ratings-for-Wheat-EP130.pdf")
PA = ("Chaudhari et al. 2024, Plant Archives 24(2):863-868 | "
      "https://www.plantarchives.org/article/121-Assessment%20of%20stem%20rust%20severity%20of%20different%20wheat%20varieties.pdf")
PAUPP = ("Punjab Agricultural University Package of Practices, via Global Agriculture quoting Dr N.K. Dhillon, "
         "Head of Plant Pathology PAU | "
         "https://www.global-agriculture.com/india-region/survey-wheat-crop-for-timely-management-of-yellow-rust/")
FB = "Fasal Bachao - Wheat Rust Diseases and their Control (Pakistan) | https://fasalbachao.com/wheat-rust-control/"
CIB = ("CIB&RC / Directorate of Plant Protection, Quarantine & Storage - Major Uses of Pesticides: Fungicides, "
       "31.03.2024 (official registered label claims) | Content/fungicides_31.03.2024.pdf")
NOLABEL = "NOT ESTABLISHED - read the label"
JMPR_NOTE = ("Not established for this label. FAO/JMPR records 15 days for propiconazole on wheat under Spain's "
             "registered GAP (0.125 kg ai/ha, 1 application) - indicative only; read your own label.")

TREAT_FIELDS = ["active_ingredient", "frac_group", "mode_of_action", "product_example", "application_rate",
                "rate_basis", "dilution", "application_method", "timing_growth_stage", "frequency", "interval",
                "preharvest_interval", "efficacy_stripe_rust", "region_validity", "source", "confidence"]

CIB_CONF = ("High - read directly from the official CIB&RC fungicides list in Content/, extracted with pypdf. "
            "Dosage columns are a.i. g/ha, formulation g or ml/ha, dilution litres/ha.")


def t(**k):
    d = {f: "" for f in TREAT_FIELDS}
    d.update(k)
    d.setdefault("application_method", "Foliar spray")
    if not d["preharvest_interval"]:
        d["preharvest_interval"] = NOLABEL
    return d


TREATMENTS = [
    # --- Pakistan: BZU Multan two-season field trial ---
    t(active_ingredient="Difenaconazole", frac_group="3", mode_of_action="DMI / triazole",
      application_rate="375 g/ha", rate_basis="per hectare", region_validity="Pakistan (Punjab, Layyah)", source=PK,
      efficacy_stripe_rust="Best of four tested; 22.2% (2018-19) and 21.1% (2019-20)",
      confidence="High - verified first-hand. The paper reports these as stripe rust severity on the modified "
                 "Cobb's scale; whether they denote severity remaining or reduction vs control is ambiguous."),
    t(active_ingredient="Propiconazole", frac_group="3", mode_of_action="DMI / triazole",
      application_rate="625 ml/ha", rate_basis="per hectare", region_validity="Pakistan (Punjab, Layyah)", source=PK,
      efficacy_stripe_rust="21.6% (2018-19) and 20.5% (2019-20)",
      confidence="High - verified first-hand; same ambiguity as above."),
    t(active_ingredient="Sulphur", frac_group="M2", mode_of_action="Multi-site contact",
      application_rate="2500 g/ha", rate_basis="per hectare", region_validity="Pakistan (Punjab, Layyah)", source=PK,
      efficacy_stripe_rust="20.7% and 19.9%",
      confidence="High - rate verified first-hand. FRAC M2 is standard classification, not stated in the paper."),
    t(active_ingredient="Metiram", frac_group="M3", mode_of_action="Multi-site contact (dithiocarbamate)",
      application_rate="625 g/ha", rate_basis="per hectare", region_validity="Pakistan (Punjab, Layyah)", source=PK,
      efficacy_stripe_rust="20.1% and 19.4% (lowest of four tested)",
      confidence="High - rate verified first-hand. FRAC M3 is standard classification, not stated in the paper."),
    # --- Punjab, India: official advisory ---
    t(active_ingredient="Propiconazole", frac_group="3", mode_of_action="DMI / triazole",
      product_example="Propiconazole 25 EC", application_rate="200 ml/acre", rate_basis="per acre",
      timing_growth_stage="On yellow rust appearance", interval="15 days",
      region_validity="Punjab, India (official advisory)", source=PAU, preharvest_interval=JMPR_NOTE,
      confidence="High - verified first-hand. Official state advisory reported in regional news, not peer-reviewed."),
    t(active_ingredient="Trifloxystrobin + Tebuconazole", frac_group="11 + 3",
      mode_of_action="QoI strobilurin + DMI triazole (two modes in one product)",
      product_example="Nativo 75 WG", application_rate="120 g/acre", rate_basis="per acre",
      timing_growth_stage="On yellow rust appearance", interval="15 days",
      region_validity="Punjab, India (official advisory)", source=PAU,
      confidence="High - verified first-hand. Built-in resistance management: two FRAC groups in one product."),
    # --- Knapsack dilution basis ---
    t(active_ingredient="Propiconazole", frac_group="3", mode_of_action="DMI / triazole",
      product_example="Propiconazole 25 EC", rate_basis="dilution in water", dilution="1 ml per litre of water",
      timing_growth_stage="From disease appearance", frequency="3 applications", interval="15 days",
      region_validity="Gujarat, India - trial was on STEM rust, not stripe rust", source=PA,
      preharvest_interval=JMPR_NOTE,
      confidence="High for the dilution figure (verified first-hand). SCOPE WARNING: from a stem rust trial. The "
                 "ml-per-litre basis is the useful part; do not treat the trial result as stripe rust evidence."),
    # --- PAU Package of Practices, with water volume ---
    t(active_ingredient="Propiconazole", frac_group="3", mode_of_action="DMI / triazole",
      product_example="Tilt / Shine / Bumper / Compas / Stilt / Markzole 25 EC", application_rate="200 ml/acre",
      rate_basis="per acre", dilution="in 200 litres water/acre (= 1 ml/litre)",
      timing_growth_stage="Immediately on observing yellow rust", region_validity="Punjab, India", source=PAUPP,
      preharvest_interval=JMPR_NOTE,
      confidence="High - fetched first-hand. Water volume specified."),
    t(active_ingredient="Trifloxystrobin + Tebuconazole", frac_group="11 + 3",
      mode_of_action="Strobilurin + triazole (two modes)", product_example="Nativo 75 WG",
      application_rate="120 g/acre", rate_basis="per acre", dilution="in 200 litres water/acre",
      timing_growth_stage="Immediately on observing yellow rust", interval="15 days",
      region_validity="Punjab, India", source=PAUPP,
      confidence="High - fetched first-hand; matches the separate Punjab Agriculture Dept advisory."),
    t(active_ingredient="Tebuconazole", frac_group="3", mode_of_action="DMI / triazole",
      product_example="Caviet 25 WG", application_rate="200 g/acre", rate_basis="per acre",
      dilution="in 200 litres water/acre", timing_growth_stage="Immediately on observing yellow rust",
      region_validity="Punjab, India", source=PAUPP, confidence="High - fetched first-hand."),
    # --- Pakistan: commercial advisory ---
    t(active_ingredient="Trifloxystrobin + Tebuconazole", frac_group="11 + 3",
      mode_of_action="Strobilurin + triazole (two modes)", product_example="Nativo 75 WG (Bayer)",
      application_rate="65 g/acre", rate_basis="per acre", region_validity="Pakistan", source=FB,
      confidence="Medium - commercial advisory site. CONFLICTS with PAU's 120 g/acre for the same product in "
                 "Indian Punjab. Follow your own country's registered label; do not average."),
    t(active_ingredient="Azoxystrobin + Difenoconazole", frac_group="11 + 3",
      mode_of_action="Strobilurin + triazole (two modes)", product_example="Amistar / Rekado",
      application_rate="200 ml/acre", rate_basis="per acre", region_validity="Pakistan", source=FB,
      confidence="Medium - commercial advisory site; rust type not distinguished."),
    t(active_ingredient="Flutriafol + Tebuconazole", frac_group="3 + 3",
      mode_of_action="Two DMI triazoles (SAME group - not resistance management)", product_example="Topguard Swat",
      application_rate="200 ml/acre", rate_basis="per acre", region_validity="Pakistan", source=FB,
      confidence="Medium - commercial advisory site. Both components are FRAC 3, so this is not a two-mode product."),
    t(active_ingredient="Difenoconazole", frac_group="3", mode_of_action="DMI / triazole",
      application_rate="200 ml/acre", rate_basis="per acre", region_validity="Pakistan", source=FB,
      confidence="Medium - commercial advisory site."),
    t(active_ingredient="Triadimefon", frac_group="3", mode_of_action="DMI / triazole",
      application_rate="100 g/acre", rate_basis="per acre", region_validity="Pakistan", source=FB,
      confidence="Medium - commercial advisory site."),
    t(active_ingredient="Sulphur", frac_group="M2", mode_of_action="Multi-site contact",
      application_rate="500 g/acre", rate_basis="per acre", region_validity="Pakistan", source=FB,
      confidence="Medium - commercial advisory site."),
    t(active_ingredient="Difenoconazole", frac_group="3", mode_of_action="DMI / triazole",
      application_rate="1 ml/kg seed", rate_basis="seed treatment", application_method="Seed treatment",
      timing_growth_stage="At sowing", region_validity="Pakistan", source=FB,
      confidence="Medium - commercial advisory site."),
    t(active_ingredient="Thiophanate methyl", frac_group="1", mode_of_action="MBC / benzimidazole",
      application_rate="2 g/kg seed", rate_basis="seed treatment", application_method="Seed treatment",
      timing_growth_stage="At sowing", region_validity="Pakistan", source=FB,
      confidence="Medium - commercial advisory site. FRAC 1 is standard classification, not stated in source."),
    t(active_ingredient="Imidacloprid + Tebuconazole", frac_group="3 (fungicide component)",
      mode_of_action="Neonicotinoid insecticide + triazole fungicide", application_rate="4 ml/kg seed",
      rate_basis="seed treatment", application_method="Seed treatment", timing_growth_stage="At sowing",
      region_validity="Pakistan", source=FB, confidence="Medium - commercial advisory site."),
]

_US = "United States labels ONLY - do not apply these rates elsewhere"
for ai, frac, moa, prod, rate, phi, eff, extra in [
    ("Tebuconazole", "3", "DMI / triazole", "Folicur 3.6 F", "4.0 fl oz/acre", "30 days", "E (Excellent)",
     " Rated NL (not labeled) for powdery mildew, Stagonospora, Septoria and tan spot."),
    ("Metconazole", "3", "DMI / triazole", "Caramba 0.75 SL", "10.0-17.0 fl oz/acre", "30 days", "E (Excellent)", ""),
    ("Prothioconazole + Tebuconazole", "3 + 3", "Two DMI triazoles (SAME FRAC group - not resistance management)",
     "Prosaro 421 SC", "6.5-8.2 fl oz/acre", "30 days", "E (Excellent)",
     " Both components are FRAC 3, so this pre-mix does NOT provide two modes of action."),
    ("Propiconazole", "3", "DMI / triazole", "Tilt 3.6 EC", "4.0 fl oz/acre",
     "Feekes 10.5 (growth-stage cutoff, not a day count)", "VG (Very Good)", ""),
    ("Pyraclostrobin", "11", "QoI strobilurin - PREVENTIVE only", "Headline 2.09 EC", "6.0-9.0 fl oz/acre",
     "Feekes 10.5", "E (Excellent) - but only preventively",
     " Source footnote: efficacy may be significantly reduced if solo strobilurin products are applied AFTER "
     "stripe rust infection has occurred."),
    ("Propiconazole + Azoxystrobin", "3 + 11", "Triazole + strobilurin (two genuine modes of action)",
     "Quilt Xcel 2.2 SE", "10.5-14.0 fl oz/acre", "Feekes 10.5", "E (Excellent)", ""),
    ("Fluxapyroxad + Pyraclostrobin", "7 + 11", "SDHI carboxamide + strobilurin", "Priaxor", "4.0-8.0 fl oz/acre",
     "Feekes 10.5", "E (Excellent)",
     " Neither component is a triazole, so curative activity on established infection is limited."),
]:
    TREATMENTS.append(t(active_ingredient=ai, frac_group=frac, mode_of_action=moa, product_example=prod,
                        application_rate=rate, rate_basis="per acre (US label)", preharvest_interval=phi,
                        efficacy_stripe_rust=eff, region_validity=_US, source=KSU,
                        confidence="High - verified first-hand from the published table." + extra))

_IN = "India (CIB&RC registered label claim)"
for ai, frac, moa, prod, rate, dil, tim, phi, extra in [
    ("Tebuconazole 50% + Trifloxystrobin 25% WG", "3 + 11", "Triazole + strobilurin (two modes)", "Nativo 75 WG",
     "300 g/ha formulation (150+75 g a.i./ha)", "300-500 litres water/ha", "Yellow rust, powdery mildew", "40 days",
     " CROSS-CHECK: PAU's 120 g/acre is ~300 g/ha, matching this registered formulation rate exactly."),
    ("Azoxystrobin 7.1% + Propiconazole 11.9% SE", "11 + 3", "Strobilurin + triazole (two modes)", "",
     "750 ml/ha formulation (56.25+93.75 g a.i./ha)", "500 litres water/ha",
     "Yellow rust (Puccinia striiformis f. sp. tritici)", "45 days", ""),
    ("Azoxystrobin 18.2% + Difenoconazole 11.4% w/w SC", "11 + 3", "Strobilurin + triazole (two modes)",
     "Amistar Top", "0.1% or 1 ml/litre water (0.03% or 0.3 g a.i./l)", "500 litres water/ha",
     "Rust & powdery mildew", "35 days", ""),
    ("Tebuconazole 25% WG", "3", "DMI / triazole", "", "750 g/ha formulation (187.5 g a.i./ha)",
     "500 litres water/ha", "Yellow rust", "41 days", ""),
    ("Tebuconazole 38.39% w/w SC", "3", "DMI / triazole", "", "600 g/ha formulation (258 g a.i./ha)",
     "375-500 litres water/ha", "Yellow rust and powdery mildew", "5 days",
     " NOTE the 5-day waiting period is dramatically shorter than the 40-55 days for other wheat rust products; "
     "useful when harvest is close, but verify against the physical label."),
    ("Fluxapyroxad 167 g/l + Pyraclostrobin 333 g/l SC", "7 + 11", "SDHI carboxamide + strobilurin (two modes)", "",
     "300 ml/ha formulation (150 g a.i./ha)", "500 litres water/ha", "Rust", "55 days",
     " CORRECTED Dec 2026: previously credited to fluopyram + tebuconazole, the product listed just above it in "
     "the PDF, which has no wheat registration."),
    ("Kresoxim-methyl 44.3% SC", "11", "QoI strobilurin", "", "500 ml/ha formulation (250 g a.i./ha)",
     "500 litres water/ha", "Rust, leaf blight", "25 days", ""),
    ("Azoxystrobin 11% + Tebuconazole 18.3% w/w SC", "11 + 3", "Strobilurin + triazole (two modes)", "",
     "750 g/ha formulation (82.5+137.25 g a.i./ha)", "500 litres water/ha", "Yellow rust",
     "Not specified in the CIB&RC table for wheat (shown as '-')", ""),
    ("Pyraclostrobin 133 g/l + Epoxiconazole 50 g/l SE", "11 + 3", "Strobilurin + triazole (two modes)", "",
     "750 ml/ha formulation (137.25 g a.i./ha)",
     "500 litres water/ha, OR 25 litres/ha with drone as spraying equipment", "Yellow rust", "47 days",
     " Includes a separate registered DRONE application volume of 25 litres/ha. CORRECTED Dec 2026: previously "
     "credited to pymetrozine + thiamethoxam + hexaconazole, the product listed just above it in the PDF, which is "
     "registered for paddy only."),
    ("Propiconazole 25% EC", "3", "DMI / triazole", "Tilt / Shine / Bumper / Compas / Stilt / Markzole",
     "500 g/ha formulation (125 g a.i./ha)", "750 litres water/ha",
     "Stripe/yellow rust; also leaf rust, stem rust and Karnal bunt at the same rate", "30 days",
     " PAU's 200 ml/acre for yellow rust (~495 ml/ha) is in line with this registered rate. CORRECTED Dec 2026: "
     "previously recorded as registered for Karnal bunt only; the extraction had stopped at the first wheat line."),
    ("Azoxystrobin 18.2% + Cyproconazole 7.3% w/w SC", "11 + 3", "Strobilurin + triazole (two modes)", "",
     "1 litre/ha formulation (0.26 kg a.i./ha)", "500 litres water/ha by knapsack sprayer, OR 20 litres/ha by drone",
     "Rust and powdery mildew", "50 days", " Added Dec 2026 from the same list; it had been missed."),
    ("Picoxystrobin 7.05% + Propiconazole 11.7% SC", "11 + 3", "Strobilurin + triazole (two modes)", "",
     "1000 ml/ha formulation (200 g a.i./ha)", "500 litres water/ha", "Yellow rust", "52 days",
     " Added Dec 2026 from the same list; it had been missed."),
]:
    TREATMENTS.append(t(active_ingredient=ai, frac_group=frac, mode_of_action=moa, product_example=prod,
                        application_rate=rate, rate_basis="per hectare", dilution=dil, timing_growth_stage=tim,
                        preharvest_interval=phi, region_validity=_IN, source=CIB,
                        confidence=CIB_CONF + extra))

PAU_SRC = ("Punjab Agricultural University - Package of Practices for Crops of Punjab, Rabi 2025-26, Wheat chapter | "
           "https://pau.edu/content/ccil/pf/pp_rabi.pdf")
PAU_CONF = "High - read directly from the PAU Package of Practices PDF in Content/, extracted with pypdf."
W = {
    "PBW 872": ("2025", "100", "152", "Moderately resistant", "Moderately resistant", "24.4", "4th wk Oct - 4th wk Nov", "Entire state", "Bold, lustrous grains. Suitable under poplar plantation"),
    "PBW 826": ("2022", "100", "148", "Moderately resistant", "Moderately resistant", "24.0", "4th wk Oct - 4th wk Nov", "Entire state", "Lustrous bold grains"),
    "PBW 869": ("2021", "101", "158", "Moderately resistant", "Resistant", "23.2", "4th wk Oct - 4th wk Nov", "Entire state / Happy Seeder & Super Seeder sowing", "Bold grains, longer coleoptile. Use 45 kg seed per acre"),
    "PBW 824": ("2021", "104", "156", "Moderately resistant", "Resistant", "23.3", "4th wk Oct - 4th wk Nov", "Entire state", ""),
    "PBW 803": ("2021", "100", "151", "Moderately resistant", "Resistant", "22.7", "4th wk Oct - 4th wk Nov", "South-Western Punjab (Bathinda, Faridkot, Fazilka, Ferozepur, Mansa, Sri Muktsar Sahib)", ""),
    "Sunehri (PBW 766)": ("2020", "106", "155", "Moderately resistant", "Resistant", "23.1", "4th wk Oct - 4th wk Nov", "Entire state", ""),
    "DBW 222": ("2020", "103", "152", "MODERATELY SUSCEPTIBLE", "Resistant", "22.3", "4th wk Oct - 4th wk Nov", "Entire state EXCEPT sub-mountainous regions", "PAU advises avoiding cultivation in sub-mountainous area"),
    "DBW 187": ("2020", "104", "153", "Moderately resistant", "Resistant", "22.6", "4th wk Oct - 4th wk Nov", "Entire state", ""),
    "HD 3226": ("2020", "106", "155", "Resistant", "Resistant", "21.9", "4th wk Oct - 4th wk Nov", "Entire state", "Good grain quality"),
    "Unnat PBW 343": ("2017", "100", "155", "Moderately resistant", "Resistant", "23.2", "4th wk Oct - 4th wk Nov", "Entire state", "Improved version of PBW 343"),
    "Unnat PBW 550": ("2017", "86", "145", "Resistant", "Resistant", "23.0", "2nd - 4th wk Nov", "Entire state", "Improved version of PBW 550. Use 45 kg seed per acre"),
    "PBW 725": ("2015", "105", "154", "Resistant", "Resistant", "22.9", "4th wk Oct - 4th wk Nov", "Entire state", "Suitable under poplar plantation"),
    "PBW 677": ("2015", "107", "157", "Moderately resistant", "Moderately resistant", "22.4", "4th wk Oct - 4th wk Nov", "Entire state", "Suitable under poplar plantation"),
    "HD 3086": ("2015", "96", "148", "SUSCEPTIBLE to new races", "Moderately susceptible", "23.0", "4th wk Oct - 4th wk Nov", "Entire state", ""),
    "PBW Biscuit 1": ("2024", "100", "157", "Resistant", "Resistant", "21.1", "4th wk Oct - 4th wk Nov", "Entire state / product specific", "Cookies and biscuits, spread factor 9.8/10"),
    "PBW Zinc 2": ("2023", "100", "154", "Resistant", "Resistant", "23.0", "4th wk Oct - 4th wk Nov", "Entire state / product specific", "High grain zinc"),
    "PBW RS1": ("2023", "87", "146", "Resistant", "Moderately resistant", "17.1", "2nd - 4th wk Nov", "Entire state", "High resistant starch, low glycemic index"),
    "PBW 1 Chapati": ("2020", "103", "154", "Moderately resistant", "Resistant", "17.2", "4th wk Oct - 4th wk Nov", "Entire state / product specific", "Premium chapati quality"),
    "PBW 1 Zn": ("2017", "103", "151", "Moderately resistant", "Resistant", "22.5", "4th wk Oct - 4th wk Nov", "Entire state / product specific", "High grain zinc"),
    "WHD 943": ("2011", "93", "154", "Resistant", "Resistant", "19.8", "4th wk Oct - 1st wk Nov", "Entire state / durum", "Durum (Wadanak), pasta; field resistance to Karnal bunt; low yellow berry"),
    "PDW 291": ("2005", "83", "155", "Resistant", "Resistant", "19.4", "4th wk Oct - 1st wk Nov", "Entire state / durum", "Durum (Wadanak), pasta; resistant to loose & flag smut; field resistance to Karnal bunt"),
    "PBW 771": ("2020", "80", "133", "Moderately resistant", "Resistant", "19.0", "4th wk Nov - 4th wk Dec", "Entire state (late sown)", ""),
    "PBW 757": ("2020", "82", "114", "Resistant", "Resistant", "15.8", "First fortnight of January", "Entire state (very late sown, January)", ""),
}
VF = ["variety_name", "release_year", "plant_height_cm", "maturity_days", "yellow_rust_resistance",
      "brown_rust_resistance", "avg_yield_q_per_acre", "sowing_window", "recommended_area", "seed_rate",
      "notes", "region", "source", "confidence", "transfers_to_pakistan"]

PKF = ["variety_name", "release_year", "institute", "plant_height_cm", "maturity_days", "yellow_rust",
       "brown_rust", "rri_yellow_rust", "tillers_per_m2", "seed_rate", "zone", "notes", "source", "confidence"]
JARP = "Journal of Agricultural Research - AKBAR-2019 release paper | http://jaragri.com/jar/index.php/jar/article/view/263"
DILP = ("SABRAO J. Breed. Genet. - DILKASH-20 release paper | "
        "https://sabraojournal.org/dilkash-20-newly-approved-wheat-variety-recommended-punjab-pakistan-supreme-yielding-potential-disease-resistance/")
MHP = ("Ahmad et al. 2023, SABRAO J. Breed. Genet. 55(3):749-759 - MH-21 release paper | "
       "https://sabraojournal.org/wp-content/uploads/2023/06/SABRAO-J-Breed-Genet-55-3-749-759-MS22-168.pdf")
BARSP = "Sajid-ur-Rahman et al. 2012, J. Agric. Res. 50(2) - BARS-09 release paper"
PJBP = "Qamar et al. 2014, Pak. J. Bot. 46(2):613-617 | https://www.pakbs.org/pjbot/PDFs/46(2)/31.pdf"

PK_VARIETIES = [
    dict(variety_name="Akbar-2019", release_year="2019", institute="Wheat Research Institute, AARI Faisalabad",
         plant_height_cm="115-120", maturity_days="140-145",
         yellow_rust="Resistant (RRI 7.42, above the desirable threshold of 7)", brown_rust="Resistant (RRI 8.97)",
         rri_yellow_rust="7.42", tillers_per_m2="380-430", seed_rate="", zone="Irrigated Punjab, Pakistan",
         notes="1000-kernel wt 40-42 g; protein 12.5-14.9%; gluten 25-30%. Out-yielded Faisalabad-08 by 1.44% and "
               "Galaxy-13 by 4.28% (provincial 2015-16).",
         source=JARP, confidence="High - fetched first-hand."),
    dict(variety_name="Dilkash-20",
         release_year="Named -20; Punjab Seed Council approval given as 2023 in the source",
         institute="Wheat Research Institute, Faisalabad", plant_height_cm="105-115",
         maturity_days="145-150 (119 to heading)",
         yellow_rust="Durable resistance via ADULT PLANT RESISTANCE genes",
         brown_rust="Durable resistance via adult plant resistance genes", rri_yellow_rust="not stated",
         tillers_per_m2="425", seed_rate="", zone="Punjab, Pakistan",
         notes="Out-yielded Faisalabad-08 and Punjab-11 by 10.86%/10.40% (station); checks by 17.40% and 12.03% "
               "(national 2018-19, 2019-20).",
         source=DILP,
         confidence="High - fetched first-hand. Name/approval-year discrepancy recorded, not reconciled."),
    dict(variety_name="MH-21", release_year="2021 (Punjab Seed Council)",
         institute="Wheat Research Institute, AARI Faisalabad", plant_height_cm="", maturity_days="",
         yellow_rust="Selected for resistance against rusts (screened on modified Cobb's scale by CDRI/NARC)",
         brown_rust="Selected for resistance against rusts", rri_yellow_rust="not stated", tillers_per_m2="",
         seed_rate="100 kg/ha (best of 75/100/125/150 in AARI trials)", zone="Irrigated Punjab, Pakistan",
         notes="Optimum sowing 1 November; yield falls ~1.3%/day of delay. Best NPK 120-114-60 kg/ha. Out-yielded "
               "Faisalabad-08 by 8.80%/1.16%/9.91% in NUWYT.",
         source=MHP, confidence="High - fetched first-hand from the supplied PDF."),
    dict(variety_name="BARS-09 (line 99FJ03)", release_year="2009",
         institute="Barani Agricultural Research Station, Fatehjang", plant_height_cm="", maturity_days="170-175",
         yellow_rust="Resistant (RRI 9 and 7.1; desirable is 7+)", brown_rust="Resistant (RRI 5 and 9)",
         rri_yellow_rust="9 and 7.1", tillers_per_m2="high tillering capacity", seed_rate="100 kg/ha",
         zone="RAINFED (barani) Punjab, Pakistan",
         notes="41.17 g 1000-grain weight; NPK 90-60-30 kg/ha; drought tolerant. The only rainfed-zone variety here.",
         source=BARSP, confidence="High - read from the supplied PDF."),
    dict(variety_name="Inqilab-91", release_year="1991", institute="", plant_height_cm="", maturity_days="",
         yellow_rust="SUSCEPTIBLE - resistance broke down via Yr27; banned for cultivation in parts of Pakistan",
         brown_rust="", rri_yellow_rust="", tillers_per_m2="", seed_rate="", zone="Punjab, Pakistan",
         notes="Does not carry Yr18. Occupied ~6 million ha up to 2007-08. DO NOT RECOMMEND.",
         source=PJBP, confidence="High - read from the supplied PDF."),
    dict(variety_name="Faisalabad-08", release_year="2008", institute="AARI Faisalabad", plant_height_cm="",
         maturity_days="",
         yellow_rust="Ageing incumbent - the standard CHECK variety in national/provincial trials, out-yielded by "
                     "every newer release in this table",
         brown_rust="", rri_yellow_rust="", tillers_per_m2="", seed_rate="", zone="Punjab, Pakistan",
         notes="Being a trial check means it is the variety being replaced. Replacement is a live question.",
         source="Composed from the Akbar-2019, Dilkash-20 and MH-21 release papers",
         confidence="High as a synthesis. NOTE: an earlier claim that Faisalabad-2008 is 'highly susceptible' was "
                    "REJECTED - its cited source covers Faisalabad-83/85 and predates the variety."),
]


def _write(path, fields, rows):
    with open(os.path.join(HERE, path), "w", newline="", encoding="utf-8") as fh:
        w = csv.DictWriter(fh, fieldnames=fields)
        w.writeheader()
        w.writerows(rows)
    print(f"  {len(rows):3d}  {path}")


if __name__ == "__main__":
    print("structured lookup tables:")
    _write("treatment_application.csv", TREAT_FIELDS, TREATMENTS)
    vrows = []
    for n, (y, h, m, yr, br, yld, win, area, note) in W.items():
        vrows.append(dict(variety_name=n, release_year=y, plant_height_cm=h, maturity_days=m,
                          yellow_rust_resistance=yr, brown_rust_resistance=br, avg_yield_q_per_acre=yld,
                          sowing_window=win, recommended_area=area,
                          seed_rate="45 kg/acre" if "45 kg" in note else "40 kg/acre (conventional sowing)",
                          notes=note, region="Punjab, India", source=PAU_SRC, confidence=PAU_CONF,
                          transfers_to_pakistan="NO"))
    _write("variety_agronomy_table.csv", VF, vrows)
    _write("pakistan_variety_table.csv", PKF, PK_VARIETIES)
