#!/bin/bash
D=/workspace/mira-addestramento
sed 's/token/tk/g' $D/riparti5.sh.log | grep -vE "^\s*\^|File \"" | tail -15 | cut -c1-300
for g in $D/giri/*; do echo "== $g t=$(cat $g/tentativi 2>/dev/null) $(ls $g | tr '\n' ' ')"; sed 's/token/tk/g' $g/addestra.log 2>/dev/null | grep -vE "^\s*\^|File \"|Fetching|Loading|^\s*$" | tail -5 | cut -c1-300; done
for p in $(pgrep -f "remoto/ciclo.sh"); do tr '\0' '\n' < /proc/$p/environ | grep -E "^MAX_TOKEN"; done
ps -eo pid,etime,args | grep -E "addestra|ciclo|sleep" | grep -v grep | cut -c1-150
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader
