#!/usr/bin/env bash
# Sola lettura: conti della coda enigmi (stati, v2, rimandati, rifatti da Mira).
exec >>/workspace/allusive-enigmi.log 2>&1
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
echo "=== conti $(date -u)"
python3 - <<'PY'
import json, os, urllib.request, urllib.parse, collections
tok = urllib.parse.quote(os.environ["AFFINITY_TOKEN"]); H = {"User-Agent": "allusive-enigmi"}
def get(p): return json.load(urllib.request.urlopen(urllib.request.Request("https://affinity.sascau1607.workers.dev" + p + ("&" if "?" in p else "?") + "k=" + tok, headers=H), timeout=60))
tutti, da = [], 0
while True:
    d = get(f"/api/enigmi?tutti=1&da={da}"); e = d.get("enigmi") or []; tutti += e
    if not e or d.get("n", da) == da: break
    da = d["n"]
print("CONTI coda totale", len(tutti), dict(collections.Counter(str(x.get("stato")) for x in tutti)))
v2 = [x for x in tutti if str(x.get("origine", "")).startswith("mira-v2")]
print("CONTI v2", len(v2), dict(collections.Counter(str(x.get("stato")) for x in v2)))
print("CONTI tornati da Mira (rivisto>0)", sum(1 for x in tutti if x.get("rivisto")), dict(collections.Counter(str(x.get("stato")) for x in tutti if x.get("rivisto"))))
r = get("/api/enigmi-da-rivedere"); print("CONTI da rivedere ora", len(r.get("enigmi") or []))
PY
