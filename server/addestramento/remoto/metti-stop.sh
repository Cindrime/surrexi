#!/bin/bash
# Ordine Andrei 8/12 00:51 UTC: finire il giro in corso, nessun giro nuovo.
D=/workspace/mira-addestramento
touch $D/STOP; echo "STOP $(hostname) $(date -u +%T)"
for g in $(ls -td $D/giri/* | head -2); do echo "$g $(ls $g | tr '\n' ' ')"; tail -n1 $g/passi.jsonl 2>/dev/null | sed 's/token/tk/g'; done
