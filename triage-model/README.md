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

## Quick start (Zain)

Run these from `triage-model/`, in order. Each step prints what to do next.

```bash
python3 -m venv .venv && ./.venv/bin/pip install -r requirements.txt
./.venv/bin/python tests/smoke_test.py               # 1 min: checks your setup works
./.venv/bin/python -m triage.download                # gets everything it can, then a status table
```

The status table lists the datasets you must download by hand (Mendeley and gts.ai have no
download API). The two Kaggle sets need `pip install kaggle` and an API token in
`~/.kaggle/kaggle.json` (Kaggle > Settings > Create New Token), or download them by hand too. Download each, unzip it into the folder the table shows, and rerun
`triage.download` until the table says all sources are ready. Also drop a few hundred of your
own phone photos (anything that isn't a crop leaf, no grass close-ups) into
`data/raw/negatives/phone/`.

```bash
./.venv/bin/python -m triage.build_dataset           # merges everything; fix UNMAPPED folders in sources.yaml
./.venv/bin/python -m triage.train --model mobilenetv3_large_100     # on a GPU
./.venv/bin/python -m triage.evaluate --run mobilenetv3_large_100
./.venv/bin/python -m triage.export --run mobilenetv3_large_100      # -> exports/mobilenetv3_large_100/
```

Send Rafay the `exports/<run>/` folder (or commit it). That is the whole deliverable.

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
  are a first draft: Zain checks the wording, the agronomist checks the disease names.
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

Without a `not_a_leaf` class the model labels a photo of a shoe as some disease.
`triage.download` fetches 2,000 random COCO photos (everyday scenes) into
`data/raw/negatives/coco/` by reading only the images it needs, not COCO's 815 MB zip. Add your
own phone photos to `data/raw/negatives/phone/`: floors, soil, walls, hands, feet, sky, blurry
shots. Leave out grass, weeds and houseplant close-ups; they look like wheat, and teaching the
model they are "not a leaf" makes it reject real wheat. Field photos get added during the
Jan-Mar collection.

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

## Training on Colab

`notebooks/training_pipeline.ipynb` trains on Google Colab (free T4), with the data zip and
all checkpoints on Google Drive. Run the cells top to bottom once per backbone, then use the
"Compare" cells, pick a winner, and run the test and export for the winner only.
Colab notes: export uses the legacy TorchScript exporter (torch 2.9+ defaults to the new one,
which needs onnxscript) and `onnxruntime==1.20.1` (1.19.2 has no Python 3.13 wheel).

Result (Dec 2026): ViT-Tiny chosen. MobileNetV3 had the best fp32 val macro-F1 (0.938) but
only 91% INT8 agreement; EfficientNet-Lite0 97%; ViT-Tiny 99.1% with equal INT8 val
macro-F1 (0.912). Test: macro-F1 0.911, yellow rust to rust pipeline 94.6%, 6.0 MB.