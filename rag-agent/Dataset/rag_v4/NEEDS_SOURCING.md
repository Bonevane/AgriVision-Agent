> **Resolved.** `pending_verification.csv` is empty: every row below was either rejected or
> re-pointed at a source read first-hand (see `decisions.csv`). Kept for the record.

# Rows still unverified (5)

Everything else from the PDFs you supplied is now integrated. These five could not be
closed and need a decision from you.

### `epidemiology_races_03` — Global susceptibility shift
- **Source:** Beddow et al. 2015, Nature Plants
- **URL:** https://www.nature.com/articles/nplants2015132
- **Status:** Beddow et al. 2015 (Nature Plants) was not among the PDFs. The '88% of world wheat' figure is
  widely requoted but I have not seen it in the paper itself.

### `varieties_regional_01` — Pakistan: PARC-developed wheat varieties
- **Source:** Ali et al. — An overview of stripe rust of wheat in Pakistan
- **URL:** https://www.researchgate.net/publication/263101425_An_overview_of_stripe_rust_of_wheat_Puccinia_striiformis_f_sp_tritici_in_Pakistan
- **Status:** The Ali et al. PARC overview was not among the PDFs (ResearchGate still 403). NOTE: this row is
  largely superseded — Pak. J. Bot. 46(2), which you did supply, gives marker-confirmed Lr34/Yr18
  carriers for Pakistan, which is strictly better than a list of released variety names.

### `varieties_regional_02` — Pakistan: recommended varieties for irrigated Punjab
- **Source:** Ali et al. — An overview of stripe rust of wheat in Pakistan
- **URL:** https://www.researchgate.net/publication/263101425_An_overview_of_stripe_rust_of_wheat_Puccinia_striiformis_f_sp_tritici_in_Pakistan
- **Status:** Same source and same situation as the PARC row above; likewise superseded by the Pak. J. Bot. data.

### `varieties_regional_13` — CIMMYT: Attila
- **Source:** Variety and translocation record (PMC7680939)
- **URL:** https://pmc.ncbi.nlm.nih.gov/articles/PMC7680939/
- **Status:** CROPSCI-57-02-789.pdf is image-based — text extraction returns binary noise. Needs OCR, or a copy
  with a text layer.

### `varieties_regional_18` — North America: Glenn
- **Source:** Registration of 'Glenn' wheat
- **URL:** https://www.researchgate.net/publication/43287913_Registration_of_'Glenn'_wheat
- **Status:** No Glenn registration was among the PDFs. Prior finding stands: Glenn is documented for Lr21, not
  the Lr16/Lr23/Yr5/Sr24 claimed in rag_v1/v2, and no Yr gene is documented for it.

## My recommendation

- **Drop the two PARC rows.** The Pak. J. Botany paper you supplied covers the same ground better,
  with marker-confirmed genes instead of an unqualified list of variety names.
- **Drop Attila and Glenn** unless you want North American coverage — neither is grown in the
  target region, and both are already correctly excluded from making false gene claims.
- **Keep chasing Beddow 2015** only if you want the headline '88%' statistic. The corpus already
  carries verified global loss figures (5.47 Mt / USD 979 M per year, and the 3.2% / 62.7% exposure
  split) that do the same job.

If you agree, say so and I'll reject all five — that takes the corpus to 89 rows, all verified.
