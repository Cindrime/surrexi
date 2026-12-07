#!/usr/bin/env bash
# Allusive (thread «enigmi v2»): produzione enigmi in più gruppi in parallelo (un posto di Mira per gruppo).
# Prima le parole concrete (dalla 32 in poi), le astratte (emozioni/concetti, 0-31) per ultime.
# Se gira ancora il vecchio gruppo 0-10, aspetta che finisca la parola in corso e poi lo ferma.
# Non cancella file e non riavvia servizi. Log: /workspace/allusive-enigmi.log
set -uo pipefail
exec >>/workspace/allusive-enigmi.log 2>&1
COMMIT=72fb6da690f16cdfe4c81f98beeb368e69128570
GRUPPI="32-106 106-179"
echo "=== gruppi $(date -u): $GRUPPI"
cd /workspace/allusive/lavoro || exit 0
R=https://raw.githubusercontent.com/Cindrime/Affinity/$COMMIT
for f in strumenti/mira/enigmi_v2.py strumenti/mira/enigmi_v2_resoconto.py; do
  b=$(basename "$f"); curl -sfL -o "$b.nuovo" "$R/$f" && mv "$b.nuovo" "$b" || echo "download fallito: $f"
done
vecchio=$(ps -eo pid,args | awk '$2=="python3" && $3=="enigmi_v2.py" && $7=="0" && $8=="10" {print $1}' | head -1)
if [[ -n "$vecchio" ]]; then
  prima=$(python3 -c 'import json;print(json.load(open("enigmi_v2_avanzamento_000-010.json")).get("in_corso"))')
  echo "vecchio gruppo $vecchio su: $prima, aspetto la fine della parola"
  for i in $(seq 1 120); do
    ora=$(python3 -c 'import json;print(json.load(open("enigmi_v2_avanzamento_000-010.json")).get("in_corso"))' 2>/dev/null)
    [[ "$ora" != "$prima" ]] && break
    kill -0 "$vecchio" 2>/dev/null || break
    sleep 30
  done
  kill "$vecchio" 2>/dev/null && echo "fermato il vecchio gruppo (era passato a: $ora) $(date -u)"
fi
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
echo "token del gioco: ${#AFFINITY_TOKEN} caratteri"
for g in $GRUPPI; do
  DA=${g%-*}; A=${g#*-}; N=$(printf '%03d-%03d' "$DA" "$A")
  if ps -eo args | grep -q "^python3 enigmi_v2.py parole_nuove.json - enigmi_v2_prod_$N.json"; then echo "$N già in corso"; continue; fi
  echo "--- avvio gruppo $N $(date -u)"
  ( ENIGMI_V2_AVANZAMENTO=enigmi_v2_avanzamento_$N.json INVIA=1 nice -n 10 \
      python3 enigmi_v2.py parole_nuove.json - enigmi_v2_prod_$N.json "$DA" "$A" > enigmi_v2_prod_$N.log 2>&1
    python3 enigmi_v2_resoconto.py enigmi_v2_prod_$N.json enigmi_v2_prod_$N.md
    echo "gruppo $N finito $(date -u)" ) &
  sleep 20
done
wait
echo "tutti i gruppi finiti $(date -u)"
