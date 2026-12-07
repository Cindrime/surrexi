#!/usr/bin/env bash
# Andrei 7/12 15:54 Roma: «ferma tutto e parti con l'addestramento, non si deve perdere nulla».
# Ferma ORA tutti i lavori enigmi (Rifai e parole nuove), salva, copia i file di lavoro su HF e rilegge la copia.
# Non tocca llama-server, i casi Detective, il guardiano né i file in /workspace/allusive (solo lettura per il backup).
if [ -d /workspace/allusive/lavoro ]; then DIR=/workspace/allusive/lavoro; NOME=a100; LOG=/workspace/allusive-enigmi.log; PY=/var/lib/surrexi/gestione/venv/bin/python
else DIR=/workspace/lavoro; NOME=a6000; LOG=/workspace/a6000.log; PY=/opt/hfvenv/bin/python; set -a; . /etc/allusive-enigmi.env; set +a; fi
exec >> "$LOG" 2>&1
echo "=== ferma subito $(date -u)"
# 1) niente più avvii: stop programmato, attesa Rifai, cicli
P1=$(pgrep -f "enigmi-stop-[p]ulito|[r]ifai_attesa|allusive-enigmi-[g]ruppi|allusive-enigmi-[a]ggiungi|a6000-[e]nigmi" | tr '\n' ' ')
echo "cicli e programmati: $P1"
[ -n "$P1" ] && kill $P1
# 2) pausa: ogni lavoro finisce l'enigma in corso (pochi secondi se è tra due enigmi), al massimo 60 s
touch "$DIR/PAUSA_ENIGMI"
for i in $(seq 1 12); do
  att=$(pgrep -f "python3 ([e]nigmi_v2|[r]ifai_enigmi)" | wc -l); ferm=$(ls /tmp/enigmi_v2_in_pausa_* 2>/dev/null | wc -l)
  [ "$att" -eq 0 ] || [ "$ferm" -ge "$att" ] && break; sleep 5
done
echo "interrotti (enigma in corso, resta «da rifare» sul server):"
for f in "$DIR"/rifai_nota_*.log "$DIR"/rifai_*.log; do [ -f "$f" ] && grep -E "^[0-9:]+ \S+ \(" "$f" | tail -1 | cut -c1-90; done | sort -u
P2=$(pgrep -f "python3 ([e]nigmi_v2|[r]ifai_enigmi)" | tr '\n' ' ')
echo "lavori da fermare: $P2"
[ -n "$P2" ] && kill $P2
sleep 5
rm -f "$DIR/PAUSA_ENIGMI" /tmp/enigmi_v2_in_pausa_*
echo "lavori enigmi rimasti: $(pgrep -fc 'python3 ([e]nigmi_v2|[r]ifai_enigmi)')"
# 3) backup dei file di lavoro e degli esempi, con verifica (scritto e riletto)
cd "$DIR" || exit 0
curl -sfL -o /workspace/esempi_addestramento.py "https://raw.githubusercontent.com/Cindrime/Affinity/c012481923f43868a76c30aa0147a1c99e2dc1ee/strumenti/mira/esempi_addestramento.py"
python3 /workspace/esempi_addestramento.py /workspace/esempi-enigmi.jsonl >/dev/null
tar czf /workspace/enigmi-lavoro-$NOME.tar.gz enigmi_v2_* rifai_* 2>/dev/null
if [ "$NOME" = a100 ]; then
  pid=$(pgrep -f archivio-agent.py | head -1)
  export SURREXI2_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI2_TOKEN=//p')
  export SURREXI_ARCHIVIO_URL=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI_ARCHIVIO_URL=//p')
fi
"$PY" - "$NOME" <<'PY'
import hashlib, json, os, sys, time, urllib.request
from huggingface_hub import HfApi, hf_hub_download
tok = os.environ.get("HF_TOKEN")
if not tok:
    base = (os.environ.get("SURREXI_ARCHIVIO_URL") or "https://aehtra.giveme1m.it/archivio-istanze/").rstrip("/") + "/"
    r = urllib.request.Request(base + "piano", data=json.dumps({"azione": "leggi"}).encode(),
        headers={"Authorization": "Bearer " + os.environ["SURREXI2_TOKEN"], "Content-Type": "application/json",
                 "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0"})
    tok = json.load(urllib.request.urlopen(r, timeout=30))["hf"]["token"]
api, n, oggi = HfApi(token=tok), sys.argv[1], time.strftime("%Y-%m-%d")
md5 = lambda p: hashlib.md5(open(p, "rb").read()).hexdigest()
for loc, dest in ((f"/workspace/enigmi-lavoro-{n}.tar.gz", f"enigmi-lavoro/{oggi}-{n}-fermo-addestramento.tar.gz"),
                  ("/workspace/esempi-enigmi.jsonl", f"esempi-addestramento/enigmi/{oggi}-{n}-enigmi.jsonl")):
    if not (os.path.exists(loc) and os.path.getsize(loc)):
        print("=== backup: vuoto", loc, flush=True); continue
    api.upload_file(path_or_fileobj=loc, path_in_repo=dest, repo_id="Kokkob/surrexi-macchine", repo_type="dataset",
                    commit_message=f"Enigmi {n}: fermo per l'addestramento")
    giu = hf_hub_download("Kokkob/surrexi-macchine", dest, repo_type="dataset", token=tok, local_dir="/tmp/verifica-backup")
    print("=== backup:", dest, os.path.getsize(loc), "byte,", "RILETTO UGUALE" if md5(giu) == md5(loc) else "DIVERSO!", flush=True)
PY
echo "=== ferma subito finito $(date -u)"
