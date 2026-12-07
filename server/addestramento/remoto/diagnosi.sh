#!/bin/bash
D=/workspace/mira-addestramento
grep -E "giro [0-9]+:|giro [0-9]+ su|fallito|materiale" $D/riparti7.sh.log | sed 's/token/tk/g' | tail -4 | cut -c1-330
for g in $(ls -d $D/giri/* | tail -1); do echo "== $g righe=$(wc -l < $g/addestra.jsonl 2>/dev/null)"; sed 's/token/tk/g' $g/passi.jsonl 2>/dev/null | tail -1; done
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader
