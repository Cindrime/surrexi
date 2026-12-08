#!/bin/bash
# llama-server di PROVA su porta 8099 (sulla scheda, ma solo quando l'addestramento non la usa).
# Uso: llama_prova.sh avvia [file-lora.gguf]  |  llama_prova.sh ferma
B=$(ls -d /workspace/surrexi2-qwen4/llama-*-cuda-sm80 /opt/mira/llama-sm86 2>/dev/null | head -1)
M=$(ls /workspace/surrexi2-qwen4/Qwen4-35B-A3B-Q4_K_M-00001-of-00003.gguf /workspace/modello/Qwen4-35B-A3B-Q4_K_M-00001-of-00003.gguf 2>/dev/null | head -1)
if [[ ${1:-} == ferma ]]; then pkill -f "llama-server.*--port 8099"; sleep 5; exit 0; fi
pkill -f "llama-server.*--port 8099"; sleep 3
extra=(); [[ -n ${2:-} ]] && extra=(--lora "$2")
BIN=$(ls $B/bin/llama-server $B/llama-server 2>/dev/null | head -1)
LD_LIBRARY_PATH=$(dirname $BIN):$B nohup setsid $BIN -m "$M" "${extra[@]}" --host 127.0.0.1 --port 8099 -c 65536 --parallel 4 -ngl 99 -t 6 \
  > /tmp/llama-prova.log 2>&1 < /dev/null &
for i in $(seq 1 90); do curl -fs -m 3 127.0.0.1:8099/health >/dev/null && { echo "llama di prova pronto (${2:-senza adattatore})"; exit 0; }; sleep 5; done
echo "llama di prova NON parte"; tail -20 /tmp/llama-prova.log; exit 1
