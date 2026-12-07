#!/bin/bash
# Prova: llama-server di Mira accetta una LoRA con le dimensioni vere sopra il Q4_K_M vero?
# Istanza a parte su porta 8099, solo CPU (-ngl 0, 2 core), non tocca i llama-server in uso. Si chiude da sola.
B=$(ls -d /opt/mira/llama-sm86 /workspace/surrexi2-qwen4/llama-*-cuda-sm80 2>/dev/null | head -1)
M=$(ls /workspace/modello/Qwen4-35B-A3B-Q4_K_M-00001-of-00003.gguf /workspace/surrexi2-qwen4/Qwen4-35B-A3B-Q4_K_M-00001-of-00003.gguf 2>/dev/null | head -1)
L=/workspace/mira-addestramento/codice/prova/prova-lora-vera.gguf
echo "binario $B modello $M"
cd /tmp && LD_LIBRARY_PATH=$B nice -n 15 timeout 600 $B/llama-server -m $M --lora $L --host 127.0.0.1 --port 8099 -c 1024 -t 2 -ngl 0 --parallel 1 > /tmp/prova-lora.log 2>&1 &
for i in $(seq 1 100); do curl -fs -m 3 127.0.0.1:8099/health >/dev/null && break; sleep 5; done
grep -iE "lora|adapter|error|fail" /tmp/prova-lora.log | head -20
echo "--- adattatori"; curl -s -m 10 127.0.0.1:8099/lora-adapters; echo
echo "--- risposta con LoRA"; curl -s -m 120 127.0.0.1:8099/completion -d '{"prompt":"La capitale d Italia è","n_predict":6}' | head -c 400; echo
pkill -f "port 8099"; sleep 2; tail -3 /tmp/prova-lora.log
