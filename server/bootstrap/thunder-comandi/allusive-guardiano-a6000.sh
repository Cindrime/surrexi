#!/usr/bin/env bash
# Allusive: guardiano Pausa/Riprendi sulla A6000 degli enigmi v2 (cartella /workspace/lavoro). Solo enigmi, niente Segnala casi.
# Token da /etc/allusive-enigmi.env. Gira fuori dalla cartella di lavoro. Non uccide produzioni, non riavvia servizi.
set -uo pipefail
exec >>/workspace/guardiano-produzione.log 2>&1
COMMIT=18d7d729d5aae40883b57acca7436e750b068399
echo "=== guardiano A6000 avvio $(date -u)"
mkdir -p /workspace/guardiano && cd /workspace/guardiano || exit 0
for f in guardiano_produzione.py rivedi_casi.py; do
  curl -sfL -o "$f.nuovo" "https://raw.githubusercontent.com/Cindrime/Affinity/$COMMIT/strumenti/mira/$f" && mv "$f.nuovo" "$f" || { echo "download fallito: $f"; exit 0; }
done
for v in $(pgrep -f '^python3 guardiano_produzione.py'); do kill "$v" && echo "fermato il guardiano vecchio $v"; done
export AFFINITY_TOKEN=$(sed -n 's/^AFFINITY_TOKEN=//p' /etc/allusive-enigmi.env)
echo "token del gioco: ${#AFFINITY_TOKEN} caratteri"
MACCHINA=A6000 ALLUSIVE_LAVORO=/workspace/lavoro RIVEDI_CASI=0 nohup setsid python3 guardiano_produzione.py >> /workspace/guardiano-produzione.log 2>&1 < /dev/null &
