#!/bin/bash
#SBATCH -J gparity
#SBATCH --gres=gpu:a30:1
#SBATCH -c 8
#SBATCH --mem=64G
#SBATCH -t 01:30:00
#SBATCH -o /scratch/%u/gshrink/parity.log
cd /scratch/$USER/gshrink
export HF_HOME=/scratch/$USER/hf
[ -f gemma-4-E2B-it.litertlm ] || ./env/bin/hf download litert-community/gemma-4-E2B-it-litert-lm gemma-4-E2B-it.litertlm --local-dir .
nvidia-smi -L
./env/bin/python -u heal/parity.py gemma-4-E2B-it.litertlm gemma-4-E2B-it 2>&1; echo "exit $?"
echo PARITY_DONE
