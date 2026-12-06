#!/bin/bash
#SBATCH -J gagent
#SBATCH -c 4
#SBATCH --mem=16G
#SBATCH -t 00:30:00
#SBATCH -o /scratch/%u/gshrink/agentdata_%j.log
# usage: sbatch heal/agentdata.sbatch agent_calls.jsonl
cd /scratch/$USER/gshrink
export HF_HOME=/scratch/$USER/hf
./env/bin/python -u heal/agent_data.py --hf gemma-4-E2B-it "$1" data 2>&1; echo "exit $?"
