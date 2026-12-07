#!/usr/bin/env bash
# Ogni ora: raccoglie gli esempi «sbagliato → corretto» degli enigmi v2 su questa macchina e li carica nel dataset
# PRIVATO Kokkob/mira-esempi-addestramento (cartella enigmi/). Niente addestramento. Log: /workspace/esempi-hf.log
exec >>/workspace/esempi-hf.log 2>&1
if pgrep -f "esempi-hf-ciclo" >/dev/null; then echo "già in corso $(date -u)"; exit 0; fi
COMMIT=c012481923f43868a76c30aa0147a1c99e2dc1ee
curl -sfL -o /workspace/esempi_addestramento.py "https://raw.githubusercontent.com/Cindrime/Affinity/$COMMIT/strumenti/mira/esempi_addestramento.py"
pid=$(pgrep -f archivio-agent.py | head -1)
export SURREXI2_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI2_TOKEN=//p')
export SURREXI_ARCHIVIO_URL=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI_ARCHIVIO_URL=//p')
exec -a esempi-hf-ciclo bash -c '
while true; do
  cd /workspace/allusive/lavoro && python3 /workspace/esempi_addestramento.py /workspace/esempi-enigmi.jsonl
  /var/lib/surrexi/gestione/venv/bin/python - <<"PY"
import json, os, time, urllib.request
from huggingface_hub import HfApi
base = (os.environ.get("SURREXI_ARCHIVIO_URL") or "https://aehtra.giveme1m.it/archivio-istanze/").rstrip("/") + "/"
r = urllib.request.Request(base + "piano", data=json.dumps({"azione": "leggi"}).encode(),
    headers={"Authorization": "Bearer " + os.environ["SURREXI2_TOKEN"], "Content-Type": "application/json",
             "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0"})
hf = json.load(urllib.request.urlopen(r, timeout=30))["hf"]
api = HfApi(token=hf["token"])
dest = "enigmi/" + time.strftime("%Y-%m-%d") + "-a100-enigmi_v2.jsonl"
api.upload_file(path_or_fileobj="/workspace/esempi-enigmi.jsonl", path_in_repo=dest, repo_id="Kokkob/mira-esempi-addestramento",
                repo_type="dataset", commit_message="Esempi enigmi dalla A100")
print("caricato", dest, os.path.getsize("/workspace/esempi-enigmi.jsonl"), time.strftime("%H:%M:%S"), flush=True)
PY
  sleep 3600
done' >/dev/null 2>&1 < /dev/null &
echo "avviato $(date -u)"
