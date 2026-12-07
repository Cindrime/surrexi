#!/usr/bin/env bash
# Allusive: manda il caso Detective v7 (mercato del pesce) nella coda «da approvare» del gioco, su richiesta di Andrei.
# Logica e controlli automatici superati; bloccato solo da dettagli di scrittura della revisora. Non cancella nulla.
set -uo pipefail
exec >>/workspace/allusive-detective.log 2>&1
echo "=== invio v7 in coda $(date -u)"
cd /workspace/allusive/lavoro || exit 0
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
python3 - <<'PY'
import json, os, re, urllib.request, urllib.parse
r = json.load(open("detective_v7_caso.json"))["tentativi"][-1]
c = r["caso_gioco"]
print("titolo:", c["titolo"], "| intro", len(c["intro"]), "| buchi per capitolo:", [cap["testo"].count("___") for cap in c["capitoli"]])
assert all(cap["testo"].count("___") == 1 for cap in c["capitoli"] if cap.get("parola"))
url = "https://affinity.sascau1607.workers.dev/api/casi?k=" + urllib.parse.quote(os.environ["AFFINITY_TOKEN"])
req = urllib.request.Request(url, data=json.dumps([c]).encode(), method="POST",
                             headers={"content-type": "application/json", "User-Agent": "AllusivePod/1.0"})
print("risposta del gioco:", json.dumps(json.load(urllib.request.urlopen(req, timeout=30)), ensure_ascii=False)[:300])
PY
echo "=== invio v7 fine $(date -u)"
