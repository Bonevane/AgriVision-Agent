# Triage model

One small image classifier that tells the app **which crop and which problem** a photo shows,
so wheat stripe rust goes to the existing rust pipeline and every other photo still gets an
answer. Owner: Zain. Task list and dataset links: the team work plan doc.

```
photo -> triage.onnx -> route
                         rust_pipeline : wheat yellow rust -> segmentation, Cobb score, rule-based advice
                         advice_card   : any other class   -> label + advice.json text
                         reject        : not a leaf, or confidence under the cutoff -> "retake photo"
```

## Setup

```bash
cd triage-model
python3 -m venv .venv
./.venv/bin/pip install -r requirements.txt
./.venv/bin/python tests/smoke_test.py     # whole pipeline on fake images, ~1 min
```

(On Rafay's Mac, `../lightweight-models/.venv/bin/python` already has everything.)
Train on a GPU (NUST HPC or Colab); everything else runs fine on a laptop.

## Steps

| Step | Command | Output |
| --- | --- | --- |
| 1. Get data | `python -m triage.download` | `data/raw/<source>/`; prints manual downloads (Mendeley, gts.ai) |
| 2. Merge | `python -m triage.build_dataset` | `data/manifest.csv`; lists UNMAPPED folders |
| 3. Fix mapping | edit `map:` in `sources.yaml`, rerun step 2 | until nothing important is unmapped |
| 4. Train | `python -m triage.train --model mobilenetv3_large_100` | `runs/<model>/best.pt` |
| 5. Evaluate | `python -m triage.evaluate --run mobilenetv3_large_100` | `runs/<model>/RESULTS.md`, retake cutoff |
| 6. Export | `python -m triage.export --run mobilenetv3_large_100` | `exports/<model>/` (the deliverable) |

Try at least `mobilenetv3_large_100`, `efficientnet_lite0` and
`vit_tiny_patch16_224.augreg_in21k_ft_in1k` (the app already runs ViT-Tiny), and keep the one
with the best **field-photo** and **unseen-source** scores at under 10 MB.

## Files to edit

- `classes.yaml`: the class list, English and Urdu names, and each class's route. The Urdu names
  are a first draft: get them checked by a native speaker, disease names by the agronomist.
- `sources.yaml`: every dataset, its licence, whether its photos are field photos, and how its
  folder names map to classes. Mapping is automatic by keyword; anything it can't place is
  reported, and you add it to `map:`.

## How the data is split

- `split: test` sources (Ethiopian wheat, Sindh cotton, PlantDoc) never touch training. Their
  score shows how the model handles photos from a dataset it has never seen, which is what a
  farmer's phone is.
- Everything else is split 80/10/10 by image hash, so a photo that appears in two datasets
  can't end up in both train and test. Exact duplicates are dropped.
- The retake cutoff is picked on validation, never on test.

## not_a_leaf images

The model needs a `not_a_leaf` class or it will label a photo of a shoe as some disease. Put
1,000-3,000 images in `data/raw/negatives/` (any folder layout) and list where they came from in
`data/raw/negatives/SOURCES.txt`:

- photos the team takes on their phones: ground, soil, sky, hands, feet, tools, tractors, walls,
  animals, blurry shots of fields (the most realistic negatives);
- a random sample of COCO 2017 val images (annotations CC BY 4.0, images under their Flickr
  licences; fine for research, check before any public release).

## Deliverable (what the app loads)

`exports/<run>/`:

| File | Contents |
| --- | --- |
| `triage.onnx` | INT8. Input `pixel_values` [N,3,224,224] float32 RGB, output `logits` [N,C] |
| `triage_preprocess.json` | resize (224x224 bilinear, whole image, no crop), /255, mean, std, retake threshold |
| `labels.json` | index -> id, crop, condition, English and Urdu name, route |
| `advice.json` | one or two lines of advice per `advice_card` class, English and Urdu (fill in `exports/advice.json`; every export copies it) |
| `RESULTS.md` | the evaluation report |

`python -m triage.export --dummy` makes an untrained model over every class with the same
files, so the app side can be built before training finishes.

Quantisation: `--quant dynamic` (default) matches the app's other models. `--quant static` is
usually more accurate for CNNs but hasn't been tried in the app yet. The export prints how often
INT8 changes the answer; above 2% is a warning.

## Done when

On held-out field photos, yellow-rust photos reach the rust pipeline at least 90% of the time,
few other photos are wrongly sent there, most non-leaf photos are rejected, and `triage.onnx` is
under 10 MB.
