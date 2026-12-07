#!/usr/bin/env bash
# Ciclo orario: esempi «sbagliato → corretto» degli enigmi → dataset PRIVATO Kokkob/surrexi-macchine, cartella esempi-addestramento/enigmi/ (il token delle macchine non vede mira-esempi-addestramento).
# Uso: esempi-hf-ciclo.sh <cartella-lavoro> <nome-macchina> <python-con-huggingface_hub> <file-log>
# Token HF: variabile HF_TOKEN (A6000, da /etc/allusive-enigmi.env) oppure dal piano dell'archivio (A100).
DIR=$1; NOME=$2; PY=$3; LOG=$4
COMMIT=c012481923f43868a76c30aa0147a1c99e2dc1ee
while true; do
  curl -sfL -o /workspace/esempi_addestramento.py \
    "https://raw.githubusercontent.com/Cindrime/Affinity/$COMMIT/strumenti/mira/esempi_addestramento.py"
  ( cd "$DIR" && python3 /workspace/esempi_addestramento.py /workspace/esempi-enigmi.jsonl >/dev/null )
  "$PY" - "$NOME" <<'PY' >> "$LOG" 2>&1
import json, os, sys, time, urllib.request
from huggingface_hub import HfApi
tok = os.environ.get("HF_TOKEN")
if not tok:
    base = (os.environ.get("SURREXI_ARCHIVIO_URL") or "https://aehtra.giveme1m.it/archivio-istanze/").rstrip("/") + "/"
    r = urllib.request.Request(base + "piano", data=json.dumps({"azione": "leggi"}).encode(),
        headers={"Authorization": "Bearer " + os.environ["SURREXI2_TOKEN"], "Content-Type": "application/json",
                 "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0"})
    tok = json.load(urllib.request.urlopen(r, timeout=30))["hf"]["token"]
f = "/workspace/esempi-enigmi.jsonl"
n = sum(1 for _ in open(f)) if os.path.exists(f) else 0
if n:
    dest = f"esempi-addestramento/enigmi/{time.strftime('%Y-%m-%d')}-{sys.argv[1]}-enigmi.jsonl"
    HfApi(token=tok).upload_file(path_or_fileobj=f, path_in_repo=dest, repo_id="Kokkob/surrexi-macchine",
                                 repo_type="dataset", commit_message=f"Esempi enigmi {sys.argv[1]}")
    print(f"=== esempi HF {time.strftime('%H:%M:%S')}: caricato {dest} ({n} esempi)", flush=True)
else:
    print(f"=== esempi HF {time.strftime('%H:%M:%S')}: nessun esempio", flush=True)
PY
  sleep 3600
done
