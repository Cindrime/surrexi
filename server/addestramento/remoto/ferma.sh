#!/bin/bash
# 17:30: libera la scheda per l'addestramento SENZA cancellare nulla.
# - produzioni Allusive in pausa (come il tasto Pausa: file PAUSA_ENIGMI + SIGSTOP dei casi Detective);
# - ciclo di riavvio di llama-server sospeso (SIGSTOP), poi llama-server chiuso;
# - A100: immagini e video sospesi (SIGSTOP: tengono RAM ma pochissima scheda).
# Tutto si riprende con riprendi.sh. Scrive cosa ha fermato in /workspace/mira-addestramento/fermati.txt.
set -u
F=/workspace/mira-addestramento/fermati.txt; : > $F
for dir in /workspace/allusive/lavoro /workspace/lavoro; do [ -d $dir ] && touch $dir/PAUSA_ENIGMI && echo "pausa-enigmi $dir" >> $F; done
for pid in $(pgrep -f "allusive-detective|detective_v|enigmi_v2|rivedi_casi"); do kill -STOP $pid && echo "stop $pid $(tr '\0' ' ' < /proc/$pid/cmdline | cut -c1-120)" >> $F; done
for pid in $(pgrep -f "surrexi2_avvio.sh|llama-gpu|avvia-llama|mira-a6000"); do kill -STOP $pid && echo "stop $pid $(tr '\0' ' ' < /proc/$pid/cmdline | cut -c1-120)" >> $F; done
for pid in $(pgrep -f "guardiano_produzione|rivedi_casi"); do kill -STOP $pid && echo "stop $pid $(tr '\0' ' ' < /proc/$pid/cmdline | cut -c1-120)" >> $F; done   # priorità all'addestramento
for pid in $(pgrep -f "uvicorn aehtra_server"); do kill -STOP $pid && echo "stop $pid $(tr '\0' ' ' < /proc/$pid/cmdline | cut -c1-120)" >> $F; done   # gateway: rilancerebbe immagini/video
for pid in $(pgrep -f "uvicorn mira_immagini|uvicorn mira_video"); do kill -STOP $pid && echo "stop $pid $(tr '\0' ' ' < /proc/$pid/cmdline | cut -c1-120)" >> $F; done
for pid in $(pgrep -x llama-server); do echo "chiuso-llama $(tr '\0' ' ' < /proc/$pid/cmdline)" >> $F; kill $pid; done
sleep 10; nvidia-smi --query-gpu=index,memory.used,memory.total --format=csv,noheader; cat $F
