#!/bin/bash
D=/workspace/mira-addestramento
grep -E "giro [0-9]+:" $D/riparti7.sh.log | sed 's/token/tk/g' | tail -3 | cut -c1-260
for g in $(ls -d $D/giri/* | tail -1); do echo "== $g"; sed 's/token/tk/g' $g/passi.jsonl 2>/dev/null | tail -1; done
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader
