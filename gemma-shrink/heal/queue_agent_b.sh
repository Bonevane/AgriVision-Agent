#!/bin/bash
# Re-heal of the 4-layer cut on cleaned tool-use data (login node: sbatch only). Run from /scratch/$USER/gshrink.
# agent_calls_b.jsonl = agent_calls.jsonl + the --offscope capture; agent_data.py now turns tool calls the
# runtime returned as text into real calls. Same settings as d29-32a otherwise.
set -e
MIX=farm_en:2,farm_ur:2,chat_en:2,chat_ur:3,wiki_ur:1,web_en:1,agent_en:3,agent_ur:2
a=$(sbatch --parsable heal/agentdata.sbatch agent_calls_b.jsonl)
d=$(sbatch --parsable -J gheal --dependency=afterok:$a,singleton heal/heal.sbatch 29,30,31,32 runs/d29-32b --steps 1000 --eval-every 100 --mix $MIX)
de=$(sbatch --parsable --dependency=afterok:$d heal/export.sbatch runs/d29-32b)
ds=$(sbatch --parsable --dependency=afterok:$de heal/score.sbatch runs/d29-32b 29,30,31,32)
echo "agentdata $a heal $d export $de score $ds"
