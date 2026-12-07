#!/bin/bash
# Prova con registro completo (i passi non comparivano nel filtro) e scelta della lunghezza massima che entra,
# dalla più lunga in giù; poi ciclo continuo. Il ciclo rifà i giri falliti con gli stessi dati.
set -u
D=/workspace/mira-addestramento; C=$D/codice; PY=$D/venv/bin/python
pkill -f "riparti.sh|remoto/ciclo.sh|prova_misurata.sh"; pkill -f "addestra_mira.py|valuta_mira.py|prepara_dataset.py"; sleep 8
export MODELLO=/workspace/cache-huggingface/qwen4-35b-a3b-fp8 PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
if nvidia-smi --query-gpu=name --format=csv,noheader | grep -q A100; then
  M=a100; L="8192 4096 2048"; DS="musr oasst2 aya simplestories"
else
  M=a6000; L="4096 2048"; DS="altered mintaka coedit smoltalk"
fi
cd /workspace/allusive 2>/dev/null || cd $D
MT=""
for x in $L; do
  echo "== $(date -u +%T) prova $M MAX_TOKEN=$x"
  DATI=$D/prova/chat.jsonl MAX_TOKEN=$x PROVA=4 ACCUMULO=1 timeout 1500 $PY $C/addestra_mira.py > $D/prova/grezzo-$M-$x.log 2>&1
  grep -E '"passo"|caricato|Error|out of memory' $D/prova/grezzo-$M-$x.log | tail -6
  if grep -q '"passo": 4' $D/prova/grezzo-$M-$x.log; then MT=$x; break; fi
done
MT=${MT:-2048}
echo "== $(date -u +%T) ciclo $M con MAX_TOKEN=$MT"
MACCHINA=$M MAX_TOKEN=$MT DATASET_MACCHINA="$DS" bash $C/remoto/ciclo.sh
