#!/bin/bash
# Riparte dopo un errore: chiude il ciclo in corso (i giri falliti verranno RIFATTI con gli stessi dati),
# installa i pacchetti mancanti, libera scheda e RAM, prova misurata, ciclo.
# Tutto ciò che chiude è annotato in fermati.txt (righe «chiuso-servizio cwd | comando») per riprenderlo allo stop.
set -u
D=/workspace/mira-addestramento; C=$D/codice; F=$D/fermati.txt
pkill -f "avvio-a100.sh|avvio-a6000.sh|remoto/ciclo.sh|prova_misurata.sh"; pkill -f "addestra_mira.py|valuta_mira.py|prepara_dataset.py"; sleep 5
$D/venv/bin/pip install -q xgrammar 2>&1 | tail -2; $D/venv/bin/python -c "import xgrammar; print('xgrammar', xgrammar.__version__)"
# libera memoria: immagini, video, voce, memoria per significato (ripartono col loro ciclo/servizio allo stop)
for pid in $(pgrep -f "uvicorn mira_immagini|uvicorn mira_video|aehtra_voce.py|surrexi2_significato"); do
  echo "chiuso-servizio $(readlink /proc/$pid/cwd) | $(tr '\0' ' ' < /proc/$pid/cmdline)" >> $F
  kill -CONT $pid; kill $pid
done
sleep 10; for pid in $(pgrep -f "uvicorn mira_immagini|uvicorn mira_video|aehtra_voce.py|surrexi2_significato"); do kill -9 $pid; done
systemctl list-units --no-pager 2>/dev/null | grep -iE "surrexi|mira|aehtra|allusive" | cut -c1-120
sleep 5; echo "--- memoria libera dopo"; nvidia-smi --query-gpu=index,memory.used,memory.total --format=csv,noheader; free -g | head -2
nvidia-smi --query-compute-apps=pid,used_memory --format=csv,noheader
if nvidia-smi --query-gpu=name --format=csv,noheader | grep -q A100; then
  M=a100; L="2048 4096 8192"; DS="musr oasst2 aya simplestories"
else
  M=a6000; L="2048 4096"; DS="altered mintaka coedit smoltalk"
fi
echo "== $(date -u +%T) prova su $M"; LUNGHEZZE="$L" bash $C/remoto/prova_misurata.sh 2>&1 | tee $D/prova-$M.txt
MT=2048
for x in $L; do grep -A12 "MAX_TOKEN=$x" $D/prova-$M.txt | grep -q picco_gb && MT=$x; done
echo "== $(date -u +%T) ciclo $M con MAX_TOKEN=$MT"
MACCHINA=$M MAX_TOKEN=$MT DATASET_MACCHINA="$DS" bash $C/remoto/ciclo.sh
