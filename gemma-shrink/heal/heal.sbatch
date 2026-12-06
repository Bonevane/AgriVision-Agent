#!/bin/bash
#SBATCH -J gheal
#SBATCH --gres=gpu:a100:1
#SBATCH -c 8
#SBATCH --mem=96G
#SBATCH -t 24:00:00
#SBATCH -o /scratch/%u/gshrink/heal_%j.log
# usage: sbatch heal/heal.sbatch 29,30,31,32 runs/d29-32 [extra heal.py args]
cd /scratch/$USER/gshrink
export HF_HOME=/scratch/$USER/hf
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
nvidia-smi -L
DROP=$1; OUT=$2; shift 2
./env/bin/python -u heal/heal.py --google gemma-4-E2B-it.litertlm --hf gemma-4-E2B-it --drop="$DROP" \
    --data data --out $OUT --bs 4 --seq 1024 "$@" 2>&1; echo "exit $?"
echo JOB_DONE
