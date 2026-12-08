#!/bin/bash
D=/workspace/mira-addestramento
tail -3 $D/riparti7.sh.log | sed 's/token/tk/g' | cut -c1-200
g=$(ls -d $D/giri/* | tail -1); echo "== $g $(cat $g/tentativi 2>/dev/null)"; sed 's/token/tk/g' $g/passi.jsonl | tail -1
sed 's/token/tk/g' $g/addestra.log | grep -vE "^\s*\^|File \"|Fetching|Loading" | tail -4 | cut -c1-250
ps -eo pid,etime,args | grep -E "addestra_mira|valuta_mira|ciclo.sh|sleep" | grep -v grep | cut -c1-120
nvidia-smi --query-gpu=memory.used,utilization.gpu --format=csv,noheader
