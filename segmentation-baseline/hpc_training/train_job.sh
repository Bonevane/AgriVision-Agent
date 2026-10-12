#!/usr/bin/env bash
#SBATCH -J vit-nwrd-retrain
#SBATCH -N 1
#SBATCH --chdir /home/USERNAME/wheat/segmentation-baseline/hpc_training
#SBATCH -o train_%j.out
#SBATCH -e train_%j.err
#SBATCH --gres=gpu:a30:1
#SBATCH --cpus-per-task=16
#SBATCH --mem=64G
#SBATCH --time=08:00:00
#SBATCH --mail-type=END

echo "Job started on $(date) on $(hostname)"
module purge
module load nvidia/latest
module load cudnn/latest
module load miniforge3/latest
export PYTHONNOUSERSITE=True
. $ANACONDA_HOME/etc/profile.d/conda.sh
conda activate wheat-vit-train
echo "Active conda env: ${CONDA_DEFAULT_ENV}"

# Set your WandB key here, or export it before `sbatch train_job.sh`, or
# leave unset to run offline (train_vit.py falls back to WANDB_MODE=offline
# automatically). Never hardcode a real key in this file if it's committed
# anywhere -- pass it via `sbatch --export=WANDB_API_KEY=xxx train_job.sh`
# or your shell environment instead.
# export WANDB_API_KEY=your_key_here

OUT=/home/USERNAME/wheat/NWRDProcessed

python train_vit.py \
  --train-dir "$OUT/train/calssification" \
  --val-dir "$OUT/val/calssification" \
  --out-dir /home/USERNAME/wheat/checkpoints

conda deactivate
module purge
echo "Job finished on $(date)"
