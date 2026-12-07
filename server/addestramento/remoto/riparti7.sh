#!/bin/bash
# Correzione «pensiero»: gli esempi senza ragionamento insegnavano a chiudere subito </think> (Mira avrebbe smesso
# di ragionare). Codice corretto (etichette spente fino a </think>). Gli adattatori già fatti NON si cancellano:
# vengono messi da parte (adattatore-senza-pensiero) e i loro giri si rifanno, dalla base, con gli stessi dati.
set -u
D=/workspace/mira-addestramento; C=$D/codice
pkill -f "riparti[1-6]?\.sh|remoto/ciclo.sh|prova_misurata.sh"; pkill -f "addestra_mira.py|valuta_mira.py|prepara_dataset.py"; sleep 10
for g in $D/giri/*; do
  if [ -d $g/adattatore ] && [ ! -d $g/adattatore-senza-pensiero ]; then
    mv $g/adattatore $g/adattatore-senza-pensiero; [ -f $g/valutazione.json ] && mv $g/valutazione.json $g/valutazione-senza-pensiero.json
    echo "messo da parte: $g/adattatore-senza-pensiero"
  fi
  [ -f $g/passi.jsonl ] && mv $g/passi.jsonl $g/passi-senza-pensiero-$(date +%H%M).jsonl
  rm -f $g/tentativi $g/abbandonato
done
if nvidia-smi --query-gpu=name --format=csv,noheader | grep -q A100; then
  M=a100; DS="musr oasst2 aya simplestories"
else
  M=a6000; DS="altered mintaka coedit smoltalk"
fi
echo "== $(date -u +%T) ciclo $M con pensiero protetto"
MACCHINA=$M MAX_TOKEN=4096 LOTTO_TOKEN=4096 ACCUMULO=2 DATASET_MACCHINA="$DS" bash $C/remoto/ciclo.sh
