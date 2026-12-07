#!/bin/bash
# Avvio completo sulla A6000 (2 schede), in sequenza: ferma (enigmi in pausa pulita, guardiano sospeso) →
# preparazione (già fatta: solo controllo) → prova misurata 2048/4096 → ciclo continuo esempi brevi e correzioni.
set -u
D=/workspace/mira-addestramento; C=$D/codice
echo "== $(date -u +%T) ferma"; bash $C/remoto/ferma.sh
df -h /workspace | tail -1; free -g | head -2
echo "== $(date -u +%T) prepara"; bash $C/remoto/prepara.sh || { echo "PREPARAZIONE FALLITA"; exit 1; }
echo "== $(date -u +%T) prova"; LUNGHEZZE="2048 4096" bash $C/remoto/prova_misurata.sh 2>&1 | tee $D/prova-a6000.txt
MT=2048; grep -A12 "MAX_TOKEN=4096" $D/prova-a6000.txt | grep -q picco_gb && MT=4096
echo "== $(date -u +%T) ciclo con MAX_TOKEN=$MT"
MACCHINA=a6000 MAX_TOKEN=$MT DATASET_MACCHINA="altered mintaka coedit smoltalk" bash $C/remoto/ciclo.sh
