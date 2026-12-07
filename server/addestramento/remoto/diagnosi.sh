#!/bin/bash
D=/workspace/mira-addestramento
for f in $D/prova/passi-* $D/giri/*/passi.jsonl; do echo "== $f"; sed 's/token/tk/g' $f | tail -6; done
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader
