#!/bin/bash
# Attiva la Mira nuova: copia il fuso verificato in attivo/ e riprende tutto ciò che ferma.sh aveva fermato
# (llama-server riparte col ciclo surrexi2_avvio.sh e carica attivo/mira-lora.gguf).
set -u
D=/workspace/mira-addestramento; F=$D/fuso/20261208-0159
cat $F/fusione.json; echo
( cd $F && sha256sum -c mira-lora.sha256 ) || { echo "impronta del fuso sbagliata: non attivo"; exit 1; }
mkdir -p $D/attivo && cp $F/mira-lora.gguf $D/attivo/mira-lora.gguf.tmp && mv $D/attivo/mira-lora.gguf.tmp $D/attivo/mira-lora.gguf
sha256sum $D/attivo/mira-lora.gguf
S=$(pgrep -af surrexi2_avvio.sh | awk '{print $3}' | head -1); echo "avvio: $S"; grep -n "mira-lora" ${S:-/dev/null} $(find / -xdev -name surrexi2_avvio.sh 2>/dev/null | head -3) 2>/dev/null | head -5
bash $D/codice/remoto/riprendi.sh
for i in $(seq 1 30); do curl -s -m 5 127.0.0.1:8086/health | grep -q ok && break; sleep 10; done
curl -s -m 5 127.0.0.1:8086/health; echo
curl -s -m 5 127.0.0.1:8086/lora-adapters; echo
pgrep -af llama-server | grep -o -- "--lora[^ ]* [^ ]*" | head
curl -s -m 120 127.0.0.1:8086/v1/chat/completions -H 'content-type: application/json' -d '{"messages":[{"role":"user","content":"Ciao Mira, presentati in una frase."}],"max_tokens":400}' | python3 -c "import sys,json; r=json.load(sys.stdin); m=r['choices'][0]['message']; print('RISPOSTA:', m.get('content','')[:400]); print('PENSIERO:', len(m.get('reasoning_content') or ''), 'caratteri')"
nvidia-smi --query-gpu=memory.used --format=csv,noheader; df -h /workspace | tail -1
