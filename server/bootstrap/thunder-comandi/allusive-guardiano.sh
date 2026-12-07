#!/usr/bin/env bash
# Allusive (thread «riquadro Detective»): avvia il guardiano delle produzioni di Mira (Affinity PR 56) e il Segnala dei casi (PR 58).
# Collega i tasti Pausa/Riprendi del pannello admin a enigmi_v2.py (file PAUSA_ENIGMI) e agli script dei casi
# Detective (SIGSTOP/SIGCONT dello script che lancia i casi), e manda lo stato vero al server ogni 30 s.
# All'avvio non applica l'interruttore che trova. Non cancella file, non uccide produzioni, non riavvia servizi.
# Gira fuori da /workspace/allusive, così da solo non tiene accesa la macchina. Log: /workspace/guardiano-produzione.log
set -uo pipefail
exec >>/workspace/guardiano-produzione.log 2>&1
COMMIT=b0ed0e279edc256aacdf011f464863c72b55162f
echo "=== guardiano avvio $(date -u)"
mkdir -p /workspace/guardiano && cd /workspace/guardiano || exit 0
for f in guardiano_produzione.py rivedi_casi.py; do
  curl -sfL -o "$f.nuovo" "https://raw.githubusercontent.com/Cindrime/Affinity/$COMMIT/strumenti/mira/$f" && mv "$f.nuovo" "$f" || { echo "download fallito: $f"; exit 0; }
done
for v in $(pgrep -f '^python3 guardiano_produzione.py'); do kill "$v" && echo "fermato il guardiano vecchio $v"; done
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
echo "token del gioco: ${#AFFINITY_TOKEN} caratteri"
nohup setsid python3 guardiano_produzione.py >> /workspace/guardiano-produzione.log 2>&1 < /dev/null &
sleep 40
tail -5 /workspace/guardiano-produzione.log
