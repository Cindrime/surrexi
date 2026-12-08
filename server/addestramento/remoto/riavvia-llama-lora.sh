#!/bin/bash
# surrexi2_avvio.sh decide --lora solo all'avvio: va rilanciato (stesso ambiente e cartella) per caricare attivo/mira-lora.gguf.
set -u
P=$(pgrep -f "bash surrexi2_avvio.sh" | head -1); [ -n "$P" ] || { echo "surrexi2_avvio.sh non trovato"; exit 1; }
CWD=$(readlink /proc/$P/cwd); umask 077; cp /proc/$P/environ /tmp/.env-avvio
echo "vecchio avvio $P in $CWD"
kill $P; sleep 1; pkill -f "llama-server.*--port 8086"; sleep 5
( while IFS= read -r -d '' kv; do export "$kv"; done < /tmp/.env-avvio; cd "$CWD"; exec setsid nohup bash surrexi2_avvio.sh >>/workspace/aehtra/surrexi2.log 2>&1 < /dev/null ) &
sleep 3; rm -f /tmp/.env-avvio
for i in $(seq 1 40); do curl -s -m 5 127.0.0.1:8086/health | grep -q ok && break; sleep 10; done
echo "health: $(curl -s -m 5 127.0.0.1:8086/health)"
echo "lora: $(curl -s -m 5 127.0.0.1:8086/lora-adapters)"
pgrep -af llama-server | grep -o -- "--lora [^ ]*"
grep -a "Adattatore di Mira\|lora" /workspace/aehtra/surrexi2.log | tail -4 | cut -c1-200
domanda() { curl -s -m 180 127.0.0.1:8086/v1/chat/completions -H 'content-type: application/json' -d "$1" | python3 -c "import sys,json; r=json.load(sys.stdin); m=r['choices'][0]['message']; print('RISPOSTA:', (m.get('content') or '')[:500].replace(chr(10),' ')); print('PENSIERO:', len(m.get('reasoning_content') or ''), 'caratteri')"; }
domanda '{"messages":[{"role":"system","content":"Sei Mira, l assistente di Surrexi."},{"role":"user","content":"Ciao Mira, presentati in una frase."}],"max_tokens":600}'
domanda '{"messages":[{"role":"user","content":"Inventa un indovinello in italiano la cui risposta è: ombra. Dammi 3 indizi dal più difficile al più facile."}],"max_tokens":1500}'
nvidia-smi --query-gpu=memory.used --format=csv,noheader
