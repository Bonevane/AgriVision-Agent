#!/bin/bash
#SBATCH -J gscore
#SBATCH -c 16
#SBATCH --mem=32G
#SBATCH -t 01:30:00
#SBATCH -o /scratch/%u/gshrink/score_%j.log
# usage: sbatch heal/score_w.sbatch runs/w8192 8192 [drop list or none]
cd /scratch/$USER/gshrink
R=$1; K=$2; D=${3:-none}; P=./env/bin/python
set -e
$P -u heal/apply_diff.py gemma-4-E2B-it.litertlm $R/diff.npz $R/tmp.litertlm --skip-mlp 15-34 2>&1
$P -u heal/width_prune.py $R/tmp.litertlm $R/healed_w.litertlm --keep $K --order width_order.npz --ints $R/diff.npz 2>&1
rm -f $R/tmp.litertlm
[ -f plain_w$K.litertlm ] || $P -u heal/width_prune.py gemma-4-E2B-it.litertlm plain_w$K.litertlm --keep $K --order width_order.npz 2>&1
C="plain_w$K.litertlm $R/healed_w.litertlm"
if [ "$D" != none ]; then
  $P -u heal/prune_layers.py $R/healed_w.litertlm $R/healed_wd.litertlm --drop $D 2>&1 | tail -1; C="$R/healed_wd.litertlm"
fi
$P -u heal/prune_score.py gemma-4-E2B-it.litertlm $C --out $R/score.jsonl 2>&1 | grep -vE '^[WI]0|^INFO|^WARNING'
echo SCORE_DONE
