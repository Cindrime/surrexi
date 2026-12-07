#!/bin/bash
D=/workspace/mira-addestramento
tail -8 $D/riparti7.sh.log | sed 's/token/tk/g' | cut -c1-250
for g in $(ls -d $D/giri/* | head -1); do sed 's/token/tk/g' $g/passi.jsonl 2>/dev/null | tail -3; sed 's/token/tk/g' $g/addestra.log | grep -iE "error" | tail -3 | cut -c1-300; done
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader
