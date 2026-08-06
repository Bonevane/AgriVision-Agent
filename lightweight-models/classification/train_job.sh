#!/usr/bin/env bash
#SBATCH -J classifier-sgd-train
#SBATCH --array=0-7
#SBATCH -N 1
#SBATCH --chdir /home/gaz46xel/wheat/Research/Lightweight-Models/classification
#SBATCH -o train_%A_%a.out
#SBATCH -e train_%A_%a.err
#SBATCH --gres=gpu:v100:1
#SBATCH --cpus-per-task=16
#SBATCH --mem=64G
#SBATCH --time=08:00:00
#SBATCH --mail-type=END

# One array job = 8 independent tasks (index 0-7 below), each trains ONE
# classifier candidate with its own GPU allocation. SLURM schedules as many
# tasks concurrently as the partition has free GPUs for -- true parallelism
# up to that limit, with the rest queuing and starting as slots free up.
# Submit with:  sbatch train_job.sh
# Check status: squeue -u $USER
# Cancel all:   scancel -J classifier-sgd-train
# Cancel one:   scancel <jobid>_<array_index>  (e.g. 123456_3 for EfficientViT)

echo "Task $SLURM_ARRAY_TASK_ID started on $(date) on $(hostname)"
module purge
module load nvidia/latest
module load cudnn/latest
module load miniforge3/latest
export PYTHONNOUSERSITE=True
. $ANACONDA_HOME/etc/profile.d/conda.sh
conda activate "$HOME/.conda/envs/wheat-classifiers-train"
echo "Active conda env: ${CONDA_DEFAULT_ENV}"

# conda activate is unreliable in this cluster's batch (sbatch) execution
# context specifically -- $CONDA_DEFAULT_ENV gets set correctly, but
# `which python` still resolves to the base miniforge3 module install
# rather than this env, even when activating by full path (confirmed:
# works fine interactively on the login node, fails only in sbatch jobs
# on compute nodes -- something in the batch shell's PATH setup wins
# over conda's). Bypassing PATH resolution entirely by calling this env's
# python binary directly, below, sidesteps the issue regardless of cause.
PYTHON_BIN="$HOME/.conda/envs/wheat-classifiers-train/bin/python"
echo "DEBUG: using python binary directly: $PYTHON_BIN"

TIMM_MODELS=(
  "mobilenetv4_conv_small.e2400_r224_in1k"
  "repvit_m0_9.dist_300e_in1k"
  "starnet_s1.in1k"
  "efficientvit_b0.r224_in1k"
  "fastvit_t8.apple_in1k"
  "swiftformer_xs.dist_in1k"
  "vit_tiny_patch16_224.augreg_in21k_ft_in1k"
  "vit_small_patch16_224.augreg_in21k_ft_in1k"
)
TIMM_MODEL="${TIMM_MODELS[$SLURM_ARRAY_TASK_ID]}"
MODEL_SLUG=$(echo "$TIMM_MODEL" | sed 's/[^a-zA-Z0-9_]/_/g')

# Expects classification_shared_data.zip already unzipped to shared_data/
# BEFORE submitting this job (once, manually -- not here, since 8 array
# tasks unzipping the same 2GB archive concurrently on a shared filesystem
# risks two tasks writing the same file at once):
#   cd /home/gaz46xel/wheat/Research/Lightweight-Models/classification
#   unzip -q classification_shared_data.zip -d shared_data
# Produces shared_data/{train,val}/calssification, matching train.py's own
# default --train-dir/--val-dir -- no absolute path needed below.

OUT=/home/gaz46xel/wheat/classifier_checkpoints/${MODEL_SLUG}_sgd
mkdir -p "$OUT"

echo "Task $SLURM_ARRAY_TASK_ID: training $TIMM_MODEL (sgd recipe) -> $OUT"

"$PYTHON_BIN" train.py \
  --timm-model "$TIMM_MODEL" \
  --recipe sgd \
  --device cuda \
  --out "$OUT"

conda deactivate
module purge
echo "Task $SLURM_ARRAY_TASK_ID finished on $(date)"
