# paper/

Everything for the research paper. The plan, hypotheses and results so far are in
[EXPERIMENT_PLAN.md](EXPERIMENT_PLAN.md).

All scripts run from the repo root with the knowledge-base venv
(`rag-agent/.venv`: Python 3.12, onnxruntime, numpy, Pillow, tokenizers, openpyxl). Nothing
needs a GPU or a download beyond what is in the repo, except the model servers for E3.

| Folder | What | Run |
|---|---|---|
| `common/` | The app's knowledge-base loader, MiniLM embedder and spray rules, in Python | (imported) |
| `retrieval/` | E1: BM25, dense, hybrid and RRF retrievers on the Q&A set | `rag-agent/.venv/bin/python -I paper/retrieval/bench.py` |
| `cases/` | Photos (`photos.py`, about 3 min), then the case set (`build_cases.py`) | `... paper/cases/photos.py`, then `... paper/cases/build_cases.py` |
| `harness/` | E3: the 10-variant ablation and scoring | see below |
| `annotation/` | The agronomist's workbook, and importing it back | `... paper/annotation/build_workbook.py --split dev` |

## Running the ablation

```bash
# plumbing check, no model
rag-agent/.venv/bin/python -I paper/harness/run.py --backend scripted --split dev

# a real model through Ollama (install Ollama, then: ollama pull qwen3:8b)
rag-agent/.venv/bin/python -I paper/harness/run.py --backend openai --model qwen3:8b --split dev
rag-agent/.venv/bin/python -I paper/harness/run.py --backend openai --model qwen3:8b --split dev --urdu

# a model whose server has no tool calling
rag-agent/.venv/bin/python -I paper/harness/run.py --backend openai --model gemma3:12b --tool-mode json --split dev
```

Answers go to `harness/runs/<model>/<en|ur>/<variant>/<case>.json` (a stopped run resumes),
and scores to `SCORES.md` / `scores.json` in the same folder. `--score-only` re-scores what
is there, for example after expert references arrive. `harness/test_metrics.py` checks the
decision reader.

## The agronomist's workbook

1. `build_workbook.py --split dev` writes `annotation/out/dev/`: the workbook and a `photos`
   folder. Send the whole folder (zip it).
2. When it comes back: `rag-agent/.venv/bin/python -I paper/annotation/import_workbook.py FILLED.xlsx`
   writes `annotation/references.jsonl` (used by the scorer) and `annotation/rules_audit.csv`
   (the cases where she disagrees with the app's rules). Give two filled workbooks for the
   same cases to get expert agreement (Cohen's kappa).

`annotation/out/` is not in git (about 50 MB of photo copies); rebuild it with the script.

## Keeping it in step with the app

The cases use a Python copy of `rust_rules.json`'s engine and the crop-stage estimate.
`mobile-app/test/paper_rules_parity_test.dart` (part of `flutter test`) fails if they drift.
If the rules change, rerun `build_cases.py`, then the test. The retriever reads the same
`mobile-app/assets/rag/v4` CSVs and MiniLM ONNX as the phone.
