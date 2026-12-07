#!/bin/bash
D=/workspace/mira-addestramento
for f in $D/prova-*.txt; do echo "--- $f"; grep -vE "^\s*\^|File \"" $f | tail -60 | cut -c1-260; done
ls -la $D/prova; tail -5 $D/riparti.sh.log | cut -c1-200
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader
