#!/bin/bash
# Il gateway (aehtra_server, porta 8000) rilancia immagini/video ogni ~15 s: i lanciatori si accumulano e, se
# partissero, prenderebbero memoria della scheda all'addestramento. Gateway in pausa (SIGSTOP, riprende con
# riprendi.sh), lanciatori chiusi. Nessun dato toccato.
F=/workspace/mira-addestramento/fermati.txt
for pid in $(pgrep -f "uvicorn aehtra_server"); do grep -q "^stop $pid " $F || { kill -STOP $pid && echo "stop $pid $(tr '\0' ' ' < /proc/$pid/cmdline | cut -c1-120)" >> $F; }; done
sleep 2
pkill -f "immagini_avvia.sh|video_avvia.sh"; sleep 3
pkill -f "uvicorn mira_immagini|uvicorn mira_video"
sleep 15; echo "sleep rimasti: $(pgrep -x sleep | wc -l); lanciatori: $(pgrep -fc 'immagini_avvia|video_avvia')"
tail -3 $F; nvidia-smi --query-gpu=memory.used,utilization.gpu --format=csv,noheader
