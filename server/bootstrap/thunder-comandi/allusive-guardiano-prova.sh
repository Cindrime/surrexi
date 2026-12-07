#!/usr/bin/env bash
# Sola lettura: perché il guardiano riceve 403 da /api/produzione-mira (stato e inizio della risposta, mai il token).
exec >>/workspace/guardiano-produzione.log 2>&1
echo "=== prova rete $(date -u)"
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
T=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
S=https://affinity.sascau1607.workers.dev
for p in /api/produzione-mira /api/casi-da-rivedere /api/aehtra/pausa-enigmi; do
  echo "$p curl: $(curl -s -m 20 -o /tmp/r.txt -w '%{http_code}' "$S$p?k=$T") $(head -c 120 /tmp/r.txt | tr '\n' ' ')"
done
python3 - "$S" "$T" <<'PY'
import sys, urllib.request, urllib.error
s, t = sys.argv[1], sys.argv[2]
for p in ("/api/produzione-mira", "/api/casi-da-rivedere"):
    try:
        r = urllib.request.urlopen(s + p + "?k=" + t, timeout=20); print(p, "urllib", r.status)
    except urllib.error.HTTPError as e:
        print(p, "urllib", e.code, e.read()[:120])
PY
