#!/usr/bin/env bash
# Stampa il token Hugging Face dal piano dell'archivio (solo per il workflow thunder-hf-a6000, che lo maschera).
pid=$(pgrep -f archivio-agent.py | head -1)
export SURREXI2_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI2_TOKEN=//p')
export SURREXI_ARCHIVIO_URL=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI_ARCHIVIO_URL=//p')
/var/lib/surrexi/gestione/venv/bin/python - <<'PY'
import json, os, urllib.request
base = (os.environ.get("SURREXI_ARCHIVIO_URL") or "https://aehtra.giveme1m.it/archivio-istanze/").rstrip("/") + "/"
r = urllib.request.Request(base + "piano", data=json.dumps({"azione": "leggi"}).encode(),
    headers={"Authorization": "Bearer " + os.environ["SURREXI2_TOKEN"], "Content-Type": "application/json",
             "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0"})
print(json.load(urllib.request.urlopen(r, timeout=30))["hf"]["token"])
PY
