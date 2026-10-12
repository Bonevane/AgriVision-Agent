#!/usr/bin/env bash
#SBATCH -J wheat-preprocess
#SBATCH -N 1
#SBATCH --chdir /home/USERNAME/wheat/segmentation-baseline/hpc_training
#SBATCH -o preprocess_%j.out
#SBATCH -e preprocess_%j.err
#SBATCH --cpus-per-task=16
#SBATCH --mem=32G
#SBATCH --time=04:00:00

# No GPU needed for preprocessing -- this is CPU-bound image work
# (patch cropping, augmentation via torchvision transforms).

echo "Job started on $(date) on $(hostname)"
module purge
module load miniforge3/latest
export PYTHONNOUSERSITE=True
. $ANACONDA_HOME/etc/profile.d/conda.sh
conda activate wheat-vit-train
echo "Active conda env: ${CONDA_DEFAULT_ENV}"

RAW=/home/USERNAME/wheat/NWRD_raw
OUT=/home/USERNAME/wheat/NWRDProcessed

python preprocess.py --source "$RAW/train" --dest "$OUT/train" --augment
python preprocess.py --source "$RAW/val" --dest "$OUT/val"

conda deactivate
module purge
echo "Job finished on $(date)"
