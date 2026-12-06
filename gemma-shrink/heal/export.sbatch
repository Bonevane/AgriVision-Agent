#!/bin/bash
#SBATCH -J gexport
#SBATCH -c 4
#SBATCH --mem=32G
#SBATCH -t 00:45:00
#SBATCH -o /scratch/%u/gshrink/export_%j.log
# usage: sbatch heal/export.sbatch runs/d29-32 [--width-order width_order.npz --width-keep 8192]
cd /scratch/$USER/gshrink
./env/bin/python -u heal/export_diff.py gemma-4-E2B-it.litertlm $1/ints.pt $1/diff.npz "${@:2}" 2>&1; echo "exit $?"
md5sum $1/diff.npz
