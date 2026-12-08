#!/bin/bash
# Prova di generazione vera di UN adattatore: conversione in GGUF (come per l'app) → llama-server di prova con --lora
# → domande fisse (prova_generazione.py) → risposte in <giro>/generazione/. Uso: prova_adattatore.sh <cartella giro>
set -u
G=$1; D=/workspace/mira-addestramento; C=$D/codice; PY=$D/venv/bin/python; L=$D/llama.cpp
BASE=/workspace/cache-huggingface/qwen4-35b-a3b-fp8; O=$G/generazione; mkdir -p $O
CUDA_VISIBLE_DEVICES="" PYTHONPATH=$L/gguf-py $PY $L/convert_lora_to_gguf.py $G/adattatore --base $BASE --outfile $O/separato.gguf --outtype f16 > $O/converti.log 2>&1 \
  && PYTHONPATH=$L/gguf-py $PY $C/unisci_qkv_gate_lora.py $O/separato.gguf $O/mira-lora.gguf >> $O/converti.log 2>&1 && rm -f $O/separato.gguf \
  || { echo "conversione fallita"; tail -5 $O/converti.log; exit 1; }
bash $C/remoto/llama_prova.sh avvia $O/mira-lora.gguf || exit 1
LLAMA=http://127.0.0.1:8099 python3 $C/prova_generazione.py $O; r=$?
bash $C/remoto/llama_prova.sh ferma
exit $r
