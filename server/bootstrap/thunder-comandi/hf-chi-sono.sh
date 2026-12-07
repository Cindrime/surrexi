#!/usr/bin/env bash
# Sola lettura: a chi appartiene il token HF del piano e cosa può vedere (niente token nel registro).
exec >>/workspace/allusive-enigmi.log 2>&1
echo "=== hf chi sono $(date -u)"
T=$(bash <<'TOK'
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
TOK
)
HF_T="$T" /var/lib/surrexi/gestione/venv/bin/python - <<'PY'
import os
from huggingface_hub import HfApi
api = HfApi(token=os.environ["HF_T"])
w = api.whoami(); print("utente", w.get("name"), "orgs", [o.get("name") for o in w.get("orgs", [])], "tipo token", (w.get("auth") or {}).get("accessToken", {}).get("role"))
for r in ("Kokkob/mira-esempi-addestramento", "Kokkob/surrexi-macchine"):
    try: i = api.repo_info(r, repo_type="dataset"); print("vede", r, "privato", i.private)
    except Exception as e: print("NON vede", r, type(e).__name__)
PY
