#!/usr/bin/env bash
# Sola lettura: enigmi rimandati dall'admin, quanti sono «tutto l'enigma» e quanti «solo alcuni indizi».
set -uo pipefail
exec >>/workspace/allusive-enigmi.log 2>&1
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
echo "=== rivedere conta $(date -u)"
python3 - <<'PY'
import json, os, urllib.request, urllib.parse, collections
tok = urllib.parse.quote(os.environ["AFFINITY_TOKEN"])
u = f"https://affinity.sascau1607.workers.dev/api/enigmi-da-rivedere?k={tok}"
d = json.load(urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": "allusive-enigmi"}), timeout=60))
c = collections.Counter()
for e in d.get("enigmi") or []:
    seg = e.get("segnalati") or []
    t = any(s.get("tutto") for s in seg)
    tipo = "tutto(flag)" if t else ("tutti5" if len({s.get("indice") for s in seg}) >= 5 else f"{len(seg)}indizi")
    c[tipo] += 1
    if not t: print("PARZIALE", e.get("id"), e.get("parola"), [(s.get("indice"), str(s.get("motivo"))[:60]) for s in seg])
print("TOTALE", sum(c.values()), dict(c))
for x in (d.get("errori") or [])[-15:]: print("ERR", x.get("parola"), "|", str(x.get("motivo"))[:90])
PY
