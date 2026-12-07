#!/bin/bash
# Riparte il ciclo con gli esempi raggruppati in lotti (molto più veloce). I giri senza adattatore si rifanno con
# gli stessi dati: azzero il contatore dei tentativi (le interruzioni di oggi non erano errori dei dati).
set -u
D=/workspace/mira-addestramento; C=$D/codice
pkill -f "riparti[1-5]?\.sh|remoto/ciclo.sh|prova_misurata.sh"; pkill -f "addestra_mira.py|valuta_mira.py|prepara_dataset.py"; sleep 10
for g in $D/giri/*; do [ -f $g/adattatore/adapter_config.json ] || rm -f $g/tentativi $g/abbandonato; done
if nvidia-smi --query-gpu=name --format=csv,noheader | grep -q A100; then
  M=a100; DS="musr oasst2 aya simplestories"
else
  M=a6000; DS="altered mintaka coedit smoltalk"
fi
echo "== $(date -u +%T) ciclo $M, lotti da 4096"
MACCHINA=$M MAX_TOKEN=4096 LOTTO_TOKEN=4096 ACCUMULO=2 DATASET_MACCHINA="$DS" bash $C/remoto/ciclo.sh
