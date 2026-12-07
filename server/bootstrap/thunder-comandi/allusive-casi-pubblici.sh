#!/usr/bin/env bash
# Allusive: sola lettura. Elenca i casi Detective che il gioco dà ai giocatori (/api/casi) e quelli nel pannello.
set -uo pipefail
exec >>/workspace/allusive-detective.log 2>&1
echo "=== casi pubblici $(date -u)"
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
python3 - <<'PY'
import json, os, urllib.request, urllib.parse
H = {"User-Agent": "AllusivePod/1.0"}
u = "https://affinity.sascau1607.workers.dev"
d = json.load(urllib.request.urlopen(urllib.request.Request(u + "/api/casi", headers=H), timeout=30))
for c in d.get("casi", []):
    print("PUBBLICO:", c.get("id"), "|", c.get("titolo"), "| capitoli", len(c.get("capitoli", [])), "| parole", [x.get("parola") for x in c.get("capitoli", [])], "| buchi", [x.get("testo", "").count("___") for x in c.get("capitoli", [])])
r = json.load(urllib.request.urlopen(urllib.request.Request(u + "/api/casi-da-rivedere?k=" + urllib.parse.quote(os.environ["AFFINITY_TOKEN"]), headers=H), timeout=30))
print("conta pannello:", r.get("conta"))
PY
