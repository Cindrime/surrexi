#!/usr/bin/env bash
# Sola lettura: quali parole di parole_nuove.json sono già nella coda enigmi del gioco (e in che stato).
set -uo pipefail
exec >>/workspace/allusive-enigmi.log 2>&1
cd /workspace/allusive/lavoro || exit 0
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
echo "=== coda enigmi $(date -u)"
python3 - <<'PY'
import json, os, urllib.request, collections
tok = os.environ["AFFINITY_TOKEN"]; tutti = []; da = 0
while True:
    u = f"https://affinity.sascau1607.workers.dev/api/enigmi?k={tok}&tutti=1&da={da}"
    d = json.load(urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent": "allusive-enigmi"}), timeout=60))
    e = d.get("enigmi") or []
    tutti += e
    if not e or d.get("n", da) == da: break
    da = d["n"]
print("in coda:", len(tutti), collections.Counter(x.get("stato") for x in tutti))
nuove = json.load(open("parole_nuove.json"))["parole"]
per = collections.defaultdict(list)
for x in tutti: per[str(x.get("parola", "")).lower().strip()].append(x)
gia = []
for i, v in enumerate(nuove):
    w = (v["parole"].get("it") or next(iter(v["parole"].values()))).lower()
    if w in per: gia.append(f"{i}:{w}[{','.join(str(x.get('stato')) + ('/v2' if x.get('lingue') or x.get('portata') else '') for x in per[w])}]")
print("parole nuove già in coda:", len(gia), "su", len(nuove))
print(" ".join(gia))
PY
