#!/bin/bash
# Queue the tool-use heal runs (login node: sbatch only). Run from /scratch/$USER/gshrink.
set -e
MIX=farm_en:2,farm_ur:2,chat_en:2,chat_ur:3,wiki_ur:1,web_en:1,agent_en:3,agent_ur:2
a=$(sbatch --parsable heal/agentdata.sbatch agent_calls.jsonl)
d=$(sbatch --parsable -J gheal --dependency=afterok:$a,singleton heal/heal.sbatch 29,30,31,32 runs/d29-32a --steps 1000 --eval-every 100 --mix $MIX)
w=$(sbatch --parsable -J gheal --dependency=afterok:$a,singleton heal/heal.sbatch "" runs/w8192a --width-keep 8192 --width-order width_order.npz --steps 1200 --eval-every 200 --mix $MIX)
de=$(sbatch --parsable --dependency=afterok:$d heal/export.sbatch runs/d29-32a)
we=$(sbatch --parsable --dependency=afterok:$w heal/export.sbatch runs/w8192a --width-order width_order.npz --width-keep 8192)
ds=$(sbatch --parsable --dependency=afterok:$de heal/score.sbatch runs/d29-32a 29,30,31,32)
ws=$(sbatch --parsable --dependency=afterok:$we heal/score_w.sbatch runs/w8192a 8192)
echo "agentdata $a heal_d $d heal_w $w export $de $we score $ds $ws"
