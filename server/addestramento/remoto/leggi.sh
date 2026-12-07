#!/bin/bash
D=/workspace/mira-addestramento
for f in $D/riparti3.sh.log; do [ -f $f ] && grep -vE "^\s*\^|File \"|FP8 quantized|use_cache" $f | tail -25 | cut -c1-260; done
for g in $(ls -d $D/giri/* 2>/dev/null | tail -3); do echo "--- $g $(cat $g/tentativi 2>/dev/null) righe=$(wc -l < $g/addestra.jsonl 2>/dev/null)"; tail -4 $g/dati.log 2>/dev/null | cut -c1-200; grep -E '"passo"|Error|caricato|salvato' $g/addestra.log 2>/dev/null | tail -3; cat $g/valuta.log 2>/dev/null | tail -2; done
nvidia-smi --query-gpu=index,memory.used,utilization.gpu --format=csv,noheader; free -g | sed -n 2p; df -h /workspace | tail -1
