# Roadmap

The product is the **farmer** flavour of `mobile-app/`. The desktop `rag-agent/` is legacy: only
its knowledge base (`rag-agent/Dataset/rag_v4`) is still used. Per-person tasks: [docs/WORK_PLAN.md](docs/WORK_PLAN.md).


## Done

- Monorepo with full histories, datasets in LFS
- On-device pipeline: rust classification + segmentation (ONNX INT8), Cobb severity, Gemma 4 E2B
  agent with tools, MiniLM + Qdrant retrieval over `rag_v4`, Open-Meteo weather
- Research/farmer build flavours, CI (analyze + tests)

## Track A: farmer app

1. **Scouting flow**: new session → photos at 5 stops across the field → field summary →
   recommendation → saved.
2. **Local storage** (SQLite): fields, sessions, photos, results, farmer logs (irrigation,
   fertiliser, sprays; "I irrigated today" button).
3. **Urdu/English** localisation, large touch targets, icons over text.
4. **Explanation screen**: mask overlay, % affected, Cobb score, and the reasons behind the advice.
5. **History**: past sessions per field, severity trend.

## Track B: decision and risk engine (pure Dart, no phone needed)

1. Rule table in one JSON file: disease × severity × crop stage × weather → no spray / monitor /
   spot spray / full spray.
2. Product table: Punjab-recommended chemicals, doses, pre-harvest intervals (AARI / DPP), checked
   by an agronomist.
3. Risk score from weather (temperature, humidity, leaf wetness) and farmer logs.
4. The LLM explains the engine's decision; it never chooses the chemical.
5. Unit tests for every rule.

## Track C: models and research

1. **Data**: request NUST/NARC yellow-rust set (Dr Rafia Mumtaz); pull IARI (CC BY), CGIAR, Zenodo
   sets; field collection plan for Jan–Mar.
2. **Multi-class classifier**: healthy, yellow / brown / stem rust, aphid, nitrogen yellowing.
   Small backbone, ONNX INT8, swapped into `FlavorConfig.farmer`.
3. **Production segmenter**: confirm PIDNet-S (or PDSNets) on the new data.
4. **LLM/VLM compression** (the research contribution): distillation, structured pruning,
   quantization, LiteRT vs llama.cpp, measured with the Benchmark tab; check that explanations stay
   consistent after compression.
