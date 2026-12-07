#!/bin/bash
D=/workspace/mira-addestramento
tail -6 $D/riparti6.sh.log | sed 's/token/tk/g' | cut -c1-250
for g in $D/giri/*; do echo "== $g righe=$(wc -l < $g/addestra.jsonl) $(ls $g | tr '\n' ' ')"; sed 's/token/tk/g' $g/passi.jsonl 2>/dev/null | tail -2; sed 's/token/tk/g' $g/valuta.log 2>/dev/null | grep -vE "Fetching|Loading|warn|^\s*$" | tail -4 | cut -c1-300; cat $g/valutazione.json 2>/dev/null | sed 's/token/tk/g'; done
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader
