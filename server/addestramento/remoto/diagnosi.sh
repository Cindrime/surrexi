#!/bin/bash
D=/workspace/mira-addestramento
grep -E "giro|RIFACCIO|fallito" $D/riparti7.sh.log | sed 's/token/tk/g' | tail -5 | cut -c1-400
for g in $D/giri/*; do echo "== $g righe=$(wc -l < $g/addestra.jsonl) $(ls $g | tr '\n' ' ')"; sed 's/token/tk/g' $g/passi.jsonl 2>/dev/null | tail -1; done
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader
