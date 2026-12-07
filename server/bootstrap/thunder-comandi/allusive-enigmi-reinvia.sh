#!/usr/bin/env bash
# Rimanda nella coda admin gli enigmi v2 completi e internazionali che il server aveva scartato come doppioni
# (prima della PR Affinity 53). Salta le parole che in coda hanno già una versione mira-v2.
set -uo pipefail
exec >>/workspace/allusive-enigmi.log 2>&1
cd /workspace/allusive/lavoro || exit 0
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
echo "=== reinvio $(date -u)"
curl -sfL -o v2_completati_a_mano.json "https://raw.githubusercontent.com/Cindrime/Affinity/b81f7d77121e3e8eb3f41a06534ad5a450f4e260/strumenti/mira/lotti/v2_completati_a_mano.json" || echo "download fallito: v2_completati_a_mano.json"
curl -sfL -o v2_completati_a_mano_2.json "https://raw.githubusercontent.com/Cindrime/Affinity/643d412dbab477acbc298d5a3154dcc384ca10ce/strumenti/mira/lotti/v2_completati_a_mano_2.json" || echo "download fallito: v2_completati_a_mano_2.json"
python3 - <<'PY'
import json, os, glob, urllib.request
tok = os.environ["AFFINITY_TOKEN"]; tutti = []; da = 0
while True:
    d = json.load(urllib.request.urlopen(urllib.request.Request(
        f"https://affinity.sascau1607.workers.dev/api/enigmi?k={tok}&tutti=1&da={da}", headers={"User-Agent": "allusive-enigmi"}), timeout=60))
    e = d.get("enigmi") or []; tutti += e
    if not e or d.get("n", da) == da: break
    da = d["n"]
v2 = {str(x.get("parola", "")).lower() for x in tutti if str(x.get("origine", "")).startswith("mira-v2")}
da_mandare = []
for f in ["v2_pilota.json", "v2_completati_a_mano.json", "v2_completati_a_mano_2.json"] + sorted(glob.glob("enigmi_v2_prod_*_lotto.json")):
    for e in json.load(open(f)):
        if e.get("portata") == "internazionale" and e["parola"].lower() not in v2 and e["parola"].lower() not in {x["parola"].lower() for x in da_mandare}:
            e["origine"] = "mira-v2"  # così il server lo tratta da v2 anche se la parola c'era già
            da_mandare.append(e)
print("già v2 in coda:", sorted(v2))
print("da mandare:", [e["parola"] for e in da_mandare])
json.dump(da_mandare, open("enigmi_v2_reinvio.json", "w"), ensure_ascii=False)
PY
[[ -s enigmi_v2_reinvio.json ]] && python3 enigmi_v2.py --invia-lotto enigmi_v2_reinvio.json
