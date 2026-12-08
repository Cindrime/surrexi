#!/bin/bash
D=/workspace/mira-addestramento
echo "== $(hostname) $(date -u +%T)"; pgrep -af "ciclo.sh|addestra_mira|valuta_mira" | grep -v pgrep | cut -c1-120
g=$(ls -td $D/giri/* | head -1); echo "$g: $(ls $g | tr '\n' ' ')"; tail -n1 $g/passi.jsonl | sed 's/token/tk/g'; cat $g/valutazione.json 2>/dev/null | head -c 400; echo
tail -n3 $D/ciclo*.log 2>/dev/null | sed 's/token/tk/g'
ls -la $D/dati/ 2>/dev/null | head; ls $D
echo "-- resto /workspace (fuori modello/cache/mira-addestramento):"
cd /workspace && du -sh $(ls -A | grep -vxE 'modello|cache-huggingface|mira-addestramento|lost\+found') 2>/dev/null
du -sh $D/* 2>/dev/null
nvidia-smi --query-gpu=memory.used,utilization.gpu --format=csv,noheader
