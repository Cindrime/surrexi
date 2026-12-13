#!/usr/bin/env bash
# Copia sulla A100 i file di Allusive che ci sono nel backup HF del pod RunPod ma mancano qui.
# Non sovrascrive e non cancella nulla. Log in /workspace/copia-allusive.log.
set -uo pipefail
exec >>/workspace/copia-allusive.log 2>&1
echo "inizio $(date -u)"
pid=$(pgrep -f archivio-agent.py | head -1)
export SURREXI2_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI2_TOKEN=//p')
export SURREXI_ARCHIVIO_URL=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI_ARCHIVIO_URL=//p')
py=/var/lib/surrexi/gestione/venv/bin/python
"$py" - <<'PY'
import json, os, shutil, urllib.request
from pathlib import Path
from huggingface_hub import HfApi, hf_hub_download
base = (os.environ.get("SURREXI_ARCHIVIO_URL") or "https://aehtra.cindrime.eu/archivio-istanze/").rstrip("/") + "/"
r = urllib.request.Request(base + "piano", data=json.dumps({"azione": "leggi"}).encode(),
    headers={"Authorization": "Bearer " + os.environ["SURREXI2_TOKEN"], "Content-Type": "application/json",
             "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0"})
hf = json.load(urllib.request.urlopen(r, timeout=30))["hf"]
fonte = "macchine/runpod-dziri4eaet9her/allusive/"
api = HfApi(token=hf["token"])
copiati = 0
for f in api.list_repo_files(hf["repo"], repo_type="dataset"):
    if not f.startswith(fonte): continue
    dest = Path("/workspace/allusive") / f[len(fonte):]
    if dest.exists(): continue
    p = hf_hub_download(hf["repo"], f, repo_type="dataset", token=hf["token"], cache_dir="/var/lib/surrexi/copia-cache")
    dest.parent.mkdir(parents=True, exist_ok=True); shutil.copy2(p, dest); copiati += 1
    print("copiato", dest, dest.stat().st_size)
print("totale copiati", copiati)
PY
ls -la /workspace/allusive/lavoro/caso3_rifinito.json /workspace/allusive/lavoro/rif.fatto
echo "fine $(date -u)"
