#!/bin/bash
# Annulla lo STOP sulla A6000: il ciclo continua come prima.
rm -f /workspace/mira-addestramento/STOP
ls -la /workspace/mira-addestramento/STOP 2>&1
pgrep -af ciclo.sh | head -3
tail -c 300 $(ls -td /workspace/mira-addestramento/giri/a6000-* | head -1)/passi.jsonl 2>/dev/null | sed 's/token/tk/g'
