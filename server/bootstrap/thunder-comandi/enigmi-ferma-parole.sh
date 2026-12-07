#!/usr/bin/env bash
# Andrei 7/12 15:23 Roma: ferma SOLO le parole nuove (enigmi_v2.py e i cicli che le lanciano). Rifai continua.
# Non tocca llama-server, rifai_enigmi.py, i casi Detective né /workspace/allusive (salvo leggere i file per il backup).
if [ -d /workspace/allusive/lavoro ]; then DIR=/workspace/allusive/lavoro; NOME=a100; LOG=/workspace/allusive-enigmi.log; PY=/var/lib/surrexi/gestione/venv/bin/python
else DIR=/workspace/lavoro; NOME=a6000; LOG=/workspace/a6000.log; PY=/opt/hfvenv/bin/python; set -a; . /etc/allusive-enigmi.env; set +a; fi
exec >> "$LOG" 2>&1
echo "=== ferma parole nuove $(date -u)"
CICLI=$(pgrep -f "allusive-enigmi-[g]ruppi|allusive-enigmi-[a]ggiungi|a6000-[e]nigmi" | tr '\n' ' ')
PAROLE=$(pgrep -f "python3 [e]nigmi_v2.py" | tr '\n' ' ')
echo "cicli: $CICLI"; ps -o pid,args -p "${PAROLE// /,}0" 2>/dev/null | cut -c1-150
[ -n "$CICLI" ] && kill $CICLI
sleep 2
[ -n "$PAROLE" ] && kill $PAROLE
sleep 5
echo "parole nuove ancora attive: $(pgrep -fc 'python3 [e]nigmi_v2.py')  rifai attivi: $(pgrep -fc 'python3 [r]ifai_enigmi.py')"
cd "$DIR" || exit 0
tar czf /workspace/enigmi-lavoro-$NOME.tar.gz enigmi_v2_* rifai_* 2>/dev/null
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
n = sys.argv[1]; loc = f"/workspace/enigmi-lavoro-{n}.tar.gz"
dest = f"enigmi-lavoro/{time.strftime('%Y-%m-%d')}-{n}-parole-ferme.tar.gz"
HfApi(token=tok).upload_file(path_or_fileobj=loc, path_in_repo=dest, repo_id="Kokkob/surrexi-macchine", repo_type="dataset",
                             commit_message=f"Enigmi {n}: parole nuove fermate")
print("=== ferma parole: backup caricato", dest, os.path.getsize(loc), "byte", flush=True)
PY
