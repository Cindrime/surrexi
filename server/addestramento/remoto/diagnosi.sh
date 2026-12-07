#!/bin/bash
D=/workspace/mira-addestramento
tail -4 $D/riparti6.sh.log | cut -c1-200
for g in $(ls -d $D/giri/* | head -1); do echo "== $g righe=$(wc -l < $g/addestra.jsonl)"; sed 's/token/tk/g' $g/passi.jsonl 2>/dev/null | tail -4; sed 's/token/tk/g' $g/addestra.log | grep -E "Error|error" | tail -3 | cut -c1-300; done
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader
