#!/bin/bash
# Avvio completo sulla A100, in sequenza e senza pause: ferma → via i soli modelli video → preparazione →
# prova misurata → ciclo continuo. Nessun dato cancellato tranne i pesi video (si riscaricano).
set -u
D=/workspace/mira-addestramento; C=$D/codice
echo "== $(date -u +%T) ferma"; bash $C/remoto/ferma.sh
echo "== $(date -u +%T) cartella video prima"; du -sh /workspace/video/* 2>/dev/null
ls -d /workspace/cache-huggingface/*/ 2>/dev/null | xargs -r du -sh
if [ -d /workspace/video/modelli ]; then
  ls -la /workspace/video/modelli > $D/video-modelli-tolti.txt; du -sh /workspace/video/modelli >> $D/video-modelli-tolti.txt
  rm -rf /workspace/video/modelli && echo "tolti /workspace/video/modelli (elenco in video-modelli-tolti.txt)"
fi
df -h /workspace | tail -1; free -g | head -2
echo "== $(date -u +%T) prepara"; bash $C/remoto/prepara.sh || { echo "PREPARAZIONE FALLITA"; exit 1; }
echo "== $(date -u +%T) prova"; bash $C/remoto/prova_misurata.sh 2>&1 | tee $D/prova-a100.txt
MT=2048
grep -A12 "MAX_TOKEN=4096" $D/prova-a100.txt | grep -q picco_gb && MT=4096
grep -A12 "MAX_TOKEN=8192" $D/prova-a100.txt | grep -q picco_gb && MT=8192
echo "== $(date -u +%T) ciclo con MAX_TOKEN=$MT"
MACCHINA=a100 MAX_TOKEN=$MT DATASET_MACCHINA="musr oasst2 aya simplestories" bash $C/remoto/ciclo.sh
