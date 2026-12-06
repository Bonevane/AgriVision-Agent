#!/bin/bash
#SBATCH -J gprep
#SBATCH --gres=gpu:a30:1
#SBATCH -c 8
#SBATCH --mem=64G
#SBATCH -t 03:00:00
#SBATCH -o /scratch/%u/gshrink/prep.log
cd /scratch/$USER/gshrink
export HF_HOME=/scratch/$USER/hf
./env/bin/python -c 'import datasets' 2>/dev/null || ./env/bin/pip install -q datasets
./env/bin/python -u heal/prep_data.py --google gemma-4-E2B-it.litertlm --hf gemma-4-E2B-it --kb kb --out data 2>&1; echo "exit $?"
echo PREP_DONE
