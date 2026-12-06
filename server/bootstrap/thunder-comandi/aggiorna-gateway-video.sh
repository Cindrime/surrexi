#!/usr/bin/env bash
# Aggiorna solo il gateway (porta 8000) sulla A100 con il nuovo prompt dei video (PR surrexi 39).
# llama-server, immagini e servizio video NON vengono toccati: un video in corso continua e l'app aspetta.
set -uo pipefail
exec >>/workspace/video/log/aggiorna-gateway.log 2>&1
echo "inizio $(date -u)"
rev=f09f38f812116e8a947d8c1d968a8382ab5643d9
curl -fsSL "https://raw.githubusercontent.com/Cindrime/surrexi/$rev/server/pubblico/pod/surrexi2_proxy_vision.py" -o /tmp/gw_proxy.py || exit 1
python3 -m py_compile /tmp/gw_proxy.py || exit 1
g=$(ss -ltnp | sed -n 's/.*:8000 .*pid=\([0-9]*\).*/\1/p' | head -1)
tr '\0' '\n' < /proc/$g/environ | grep -E '^(SURREXI_[A-Z_]*|HF_HOME|AEHTRA_[A-Z_]*)=' > /tmp/gw_env
cp -f /tmp/gw_proxy.py /workspace/aehtra/script/surrexi2_proxy_vision.py
kill "$g"
ok=0
for i in $(seq 60); do sleep 3; curl -sf -m 3 127.0.0.1:8000/salute >/dev/null && { ok=1; break; }; done
if [[ $ok == 0 ]]; then
  echo "il gateway non è ripartito da solo: lo rilancio"
  cd /var/lib/surrexi/gestione && env $(xargs < /tmp/gw_env) nohup setsid bash inferenza.sh >> /workspace/aehtra/surrexi2.log 2>&1 < /dev/null &
  for i in $(seq 60); do sleep 3; curl -sf -m 3 127.0.0.1:8000/salute >/dev/null && { ok=1; break; }; done
fi
echo "gateway attivo: $ok · prompt video nuovo: $(grep -c _ISTRUZIONI_VIDEO /workspace/aehtra/script/surrexi2_proxy_vision.py)"
# Il file servito dal bootstrap potrebbe essere ancora vecchio se il deploy non è finito: lo segnalo.
grep -c _ISTRUZIONI_VIDEO /workspace/aehtra/script/surrexi2_proxy_vision.py
echo "fine $(date -u)"
