#!/bin/bash
D=/workspace/mira-addestramento
grep -vE "^\s*\^|File \"|FP8 quantized|use_cache" $D/riparti5.sh.log 2>/dev/null | tail -20 | cut -c1-260
for f in $(ls -t $D/prova/grezzo-*.log 2>/dev/null | head -1); do echo "=== $f"; grep -vE "Fetching|Loading|^\s*$" $f | tail -8 | cut -c1-260; done
for g in $(ls -d $D/giri/* 2>/dev/null | tail -2); do echo "--- $g t=$(cat $g/tentativi 2>/dev/null)"; tail -3 $g/passi.jsonl 2>/dev/null; grep -E "Error|salvato" $g/addestra.log 2>/dev/null | tail -2; done
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader; uptime
