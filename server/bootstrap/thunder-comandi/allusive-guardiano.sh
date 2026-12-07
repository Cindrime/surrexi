#!/usr/bin/env bash
# Allusive (thread «riquadro Detective»): avvia il guardiano delle produzioni di Mira (Affinity PR 56).
# Collega i tasti Pausa/Riprendi del pannello admin a enigmi_v2.py (file PAUSA_ENIGMI) e agli script dei casi
# Detective (SIGSTOP/SIGCONT dello script che lancia i casi), e manda lo stato vero al server ogni 30 s.
# All'avvio non applica l'interruttore che trova. Non cancella file, non uccide produzioni, non riavvia servizi.
# Gira fuori da /workspace/allusive, così da solo non tiene accesa la macchina. Log: /workspace/guardiano-produzione.log
set -uo pipefail
exec >>/workspace/guardiano-produzione.log 2>&1
COMMIT=871b3a5c85f95b29e6dd04c6f7c2c81879a00ab4
echo "=== guardiano avvio $(date -u)"
mkdir -p /workspace/guardiano && cd /workspace/guardiano || exit 0
curl -sfL -o guardiano_produzione.py.nuovo "https://raw.githubusercontent.com/Cindrime/Affinity/$COMMIT/strumenti/mira/guardiano_produzione.py" \
  && mv guardiano_produzione.py.nuovo guardiano_produzione.py || { echo "download fallito"; exit 0; }
for v in $(pgrep -f '^python3 guardiano_produzione.py'); do kill "$v" && echo "fermato il guardiano vecchio $v"; done
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
echo "token del gioco: ${#AFFINITY_TOKEN} caratteri"
nohup setsid python3 guardiano_produzione.py >> /workspace/guardiano-produzione.log 2>&1 < /dev/null &
sleep 40
tail -5 /workspace/guardiano-produzione.log
