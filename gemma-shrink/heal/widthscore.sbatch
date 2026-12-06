#!/bin/bash
#SBATCH -J gwscore
#SBATCH --gres=gpu:a100:1
#SBATCH -c 8
#SBATCH --mem=96G
#SBATCH -t 02:00:00
#SBATCH -o /scratch/%u/gshrink/wscore_%j.log
cd /scratch/$USER/gshrink
export HF_HOME=/scratch/$USER/hf
./env/bin/python -u heal/width_scores.py --google gemma-4-E2B-it.litertlm --hf gemma-4-E2B-it --data data --out width_order.npz 2>&1; echo "exit $?"
