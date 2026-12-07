#!/bin/bash
# 17:30, DOPO ferma.sh: prova vera su questa macchina. 5 passi per lunghezza, stampa memoria e secondi/passo.
set -u
D=/workspace/mira-addestramento; C=$D/codice; PY=$D/venv/bin/python
export MODELLO=/workspace/cache-huggingface/qwen4-35b-a3b-fp8 PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
mkdir -p $D/prova && cd /workspace/allusive 2>/dev/null || cd $D   # cartella allusive: la macchina conta come «al lavoro»
# esempi lunghi veri per la prova: casi Detective (se ci sono) e chat oasst2
ls /workspace/allusive/addestramento_mira/*.jsonl >/dev/null 2>&1 && head -n 400 /workspace/allusive/addestramento_mira/oasst2.jsonl > $D/prova/chat.jsonl
for L in 2048 4096 8192; do
  echo "== MAX_TOKEN=$L"
  DATI=$D/prova/*.jsonl MAX_TOKEN=$L PROVA=5 ACCUMULO=1 timeout 1800 $PY $C/addestra_mira.py 2>&1 | grep -vE "Warning|warn|it/s\]" | tail -12
done
nvidia-smi --query-gpu=index,memory.used,memory.total --format=csv,noheader
