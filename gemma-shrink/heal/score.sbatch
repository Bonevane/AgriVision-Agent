#!/bin/bash
#SBATCH -J gscore
#SBATCH -c 16
#SBATCH --mem=32G
#SBATCH -t 01:30:00
#SBATCH -o /scratch/%u/gshrink/score_%j.log
# usage: sbatch heal/score.sbatch runs/d29-32 29,30,31,32
cd /scratch/$USER/gshrink
R=$1; D=$2; P=./env/bin/python
set -e
$P -u heal/apply_diff.py gemma-4-E2B-it.litertlm $R/diff.npz $R/healed_full.litertlm 2>&1
$P -u heal/prune_layers.py $R/healed_full.litertlm $R/healed_pruned.litertlm --drop $D 2>&1 | tail -3
[ -f plain_$D.litertlm ] || $P -u heal/prune_layers.py gemma-4-E2B-it.litertlm plain_$D.litertlm --drop $D 2>&1 | tail -3
rm -f $R/healed_full.litertlm
$P -u heal/prune_score.py gemma-4-E2B-it.litertlm plain_$D.litertlm $R/healed_pruned.litertlm --out $R/score.jsonl 2>&1 | grep -vE '^[WI]0|^INFO|^WARNING'
echo SCORE_DONE
