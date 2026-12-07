#!/usr/bin/env bash
# Stop pulito dei lavori enigmi prima dell'addestramento (Andrei 7/12: alle 17:30 Roma le macchine addestrano).
# 16:00 UTC: file PAUSA_ENIGMI (ogni lavoro finisce la parola/l'enigma in corso e si ferma, i risultati sono già salvati).
# 16:28 UTC: ferma i cicli e i lavori rimasti, carica gli esempi e una copia dei file di lavoro su HF
# (dataset privato Kokkob/surrexi-macchine, cartelle esempi-addestramento/ e enigmi-lavoro/). Tocca solo gli enigmi.
# Uso: enigmi-stop-pulito.sh  (capisce da solo se è la A100 o la A6000)
if [ -d /workspace/allusive/lavoro ]; then DIR=/workspace/allusive/lavoro; NOME=a100; LOG=/workspace/allusive-enigmi.log; PY=/var/lib/surrexi/gestione/venv/bin/python
else DIR=/workspace/lavoro; NOME=a6000; LOG=/workspace/a6000.log; PY=/opt/hfvenv/bin/python; set -a; . /etc/allusive-enigmi.env; set +a; fi
exec >> "$LOG" 2>&1
PAUSA=${PAUSA_UTC:-16:00}; FINE=${FINE_UTC:-16:28}
echo "=== stop pulito enigmi programmato: pausa $PAUSA UTC, fine $FINE UTC ($(date -u))"
attendi() { while [ "$(date -u +%H:%M)" \< "$1" ]; do sleep 20; done; }
attendi "$PAUSA"
echo "=== stop pulito: pausa $(date -u)"
while [ "$(date -u +%H:%M)" \< "$FINE" ]; do
  touch "$DIR/PAUSA_ENIGMI"
  pgrep -f "python3 ([e]nigmi_v2|[r]ifai_enigmi)" >/dev/null || break
  sleep 20
done
echo "=== stop pulito: fermo i lavori $(date -u); ancora attivi: $(pgrep -fc 'python3 ([e]nigmi_v2|[r]ifai_enigmi)')"
pkill -f "allusive-enigmi-[g]ruppi|allusive-enigmi-[a]ggiungi|a6000-[e]nigmi|[r]ifai_attesa" ; sleep 2
pkill -f "python3 ([e]nigmi_v2|[r]ifai_enigmi)" ; sleep 5
cd "$DIR" || exit 0
curl -sfL -o /workspace/esempi_addestramento.py "https://raw.githubusercontent.com/Cindrime/Affinity/c012481923f43868a76c30aa0147a1c99e2dc1ee/strumenti/mira/esempi_addestramento.py"
python3 /workspace/esempi_addestramento.py /workspace/esempi-enigmi.jsonl >/dev/null
tar czf /workspace/enigmi-lavoro-$NOME.tar.gz enigmi_v2_* rifai_* PAUSA_ENIGMI 2>/dev/null
if [ "$NOME" = a100 ]; then
  pid=$(pgrep -f archivio-agent.py | head -1)
  export SURREXI2_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI2_TOKEN=//p')
  export SURREXI_ARCHIVIO_URL=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI_ARCHIVIO_URL=//p')
fi
"$PY" - "$NOME" <<'PY'
import json, os, sys, time, urllib.request
from huggingface_hub import HfApi
tok = os.environ.get("HF_TOKEN")
if not tok:
    base = (os.environ.get("SURREXI_ARCHIVIO_URL") or "https://aehtra.giveme1m.it/archivio-istanze/").rstrip("/") + "/"
    r = urllib.request.Request(base + "piano", data=json.dumps({"azione": "leggi"}).encode(),
        headers={"Authorization": "Bearer " + os.environ["SURREXI2_TOKEN"], "Content-Type": "application/json",
                 "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0"})
    tok = json.load(urllib.request.urlopen(r, timeout=30))["hf"]["token"]
api, n, oggi = HfApi(token=tok), sys.argv[1], time.strftime("%Y-%m-%d")
for loc, dest in (("/workspace/esempi-enigmi.jsonl", f"esempi-addestramento/enigmi/{oggi}-{n}-enigmi.jsonl"),
                  (f"/workspace/enigmi-lavoro-{n}.tar.gz", f"enigmi-lavoro/{oggi}-{n}-fine-giornata.tar.gz")):
    if os.path.exists(loc) and os.path.getsize(loc):
        api.upload_file(path_or_fileobj=loc, path_in_repo=dest, repo_id="Kokkob/surrexi-macchine", repo_type="dataset",
                        commit_message=f"Enigmi {n}: stop prima dell'addestramento")
        print("=== stop pulito: caricato", dest, os.path.getsize(loc), "byte", flush=True)
PY
rm -f "$DIR/PAUSA_ENIGMI"
echo "=== stop pulito: finito $(date -u). Lavori enigmi rimasti: $(pgrep -fc 'python3 ([e]nigmi_v2|[r]ifai_enigmi)')"
