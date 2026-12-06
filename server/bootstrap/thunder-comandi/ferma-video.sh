#!/usr/bin/env bash
# Ferma solo il servizio video Wan (porta 8021) sulla A100, senza cancellare file. Prima salva gli errori.
set -uo pipefail
out=/workspace/video/log/fermato.log
exec >>"$out" 2>&1
echo "=== fermato $(date -u)"
curl -s -m 5 127.0.0.1:8021/stato; echo
grep -a -iE 'error|errore|memoria|Traceback|Exception|video [0-9]|raise|File "' /workspace/video/log/servizio.log | grep -v 'GET /' | tail -n 40 | cut -c1-400
pid=$(ss -ltnp | sed -n 's/.*:8021 .*pid=\([0-9]*\).*/\1/p' | head -1)
[[ -n $pid ]] && kill "$pid" && sleep 5
ss -ltn | grep -q ':8021 ' && echo "ANCORA ATTIVO" || echo "servizio video fermato"
nvidia-smi --query-gpu=memory.used,memory.total --format=csv,noheader
