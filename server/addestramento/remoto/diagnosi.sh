#!/bin/bash
D=/workspace/mira-addestramento
for g in $(ls -d $D/giri/* | tail -2); do echo "== $g righe=$(wc -l < $g/addestra.jsonl)"; sed 's/token/tk/g' $g/passi.jsonl 2>/dev/null | tail -3; done
pgrep -fa "uvicorn aehtra_server|_avvia.sh" | cut -c1-100; echo "sleep: $(pgrep -x sleep | wc -l)"
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader
