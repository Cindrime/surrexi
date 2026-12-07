#!/usr/bin/env bash
# Allusive enigmi v2: aggiunge un TERZO lavoro (un posto di Mira in più, Andrei 7/12: la chat di Mira ora non gli serve)
# senza fermare i gruppi già in corso. Rifà col codice nuovo 106-127 e poi 32-56, saltando le parole già pronte.
set -uo pipefail
exec >>/workspace/allusive-enigmi.log 2>&1
COMMIT=6991c756dc253fd79c8be31349b7a097599c8996
SALTA="orbita,falegname,pescatore,costellazione,nebulosa,supernova,tramonto,origami,ritratto,affresco,bradipo,metronomo,unicorno"
echo "=== terzo lavoro $(date -u)"
cd /workspace/allusive/lavoro || exit 0
if ps -eo args | grep -q "^python3 enigmi_v2.py parole_nuove.json - enigmi_v2_prod_106-127.json"; then echo "terzo lavoro già in corso"; exit 0; fi
curl -sfL -o enigmi_v2_terzo.py "https://raw.githubusercontent.com/Cindrime/Affinity/$COMMIT/strumenti/mira/enigmi_v2.py" || { echo "download fallito"; exit 0; }
cp enigmi_v2_terzo.py enigmi_v2.py
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
for g in 106-127 32-56; do
  DA=${g%-*}; A=${g#*-}; N=$(printf '%03d-%03d' "$DA" "$A")
  echo "--- terzo lavoro: gruppo $N $(date -u)"
  ENIGMI_V2_SALTA="$SALTA" ENIGMI_V2_AVANZAMENTO=enigmi_v2_avanzamento_$N.json INVIA=1 nice -n 10 \
    python3 enigmi_v2.py parole_nuove.json - enigmi_v2_prod_$N.json "$DA" "$A" > enigmi_v2_prod_$N.log 2>&1
  python3 enigmi_v2_resoconto.py enigmi_v2_prod_$N.json enigmi_v2_prod_$N.md
  echo "gruppo $N finito $(date -u)"
done
