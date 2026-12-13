#!/usr/bin/env bash
# Solo lettura: perché il backup HF (archivio-agent) non avanza. Non stampa token.
set +e
pid=$(pgrep -f 'archivio-agent.py' | head -1)
echo "=== ora $(date -u)  pid agent=$pid"
ps -o pid,ppid,stat,etime,pcpu,rss,nlwp,args -p "$pid" | cut -c1-200
echo "--- albero"; ps -eo pid,ppid,etime,args --forest | grep -v ' \[' | cut -c1-160 | head -60
echo "--- cgroup"; cat /proc/$pid/cgroup; systemctl status surrexi-thunder --no-pager 2>/dev/null | head -12 | cut -c1-200
echo "--- wchan/thread"; for t in /proc/$pid/task/*; do echo "$(basename $t) $(cat $t/stat | awk '{print $3}') $(cat $t/wchan 2>/dev/null) $(cat $t/comm)"; done | head -40
echo "--- connessioni"; ss -tnpi 2>/dev/null | grep -A1 "pid=$pid," | cut -c1-250
echo "--- fd aperti (file)"; ls -l /proc/$pid/fd 2>/dev/null | grep -v -E 'socket|pipe|/dev/' | awk '{print $NF}' | head -20
echo "--- io"; cat /proc/$pid/io; sleep 10; echo "dopo 10s"; cat /proc/$pid/io
echo "--- registro"; ls -la /workspace/archivio.log; tail -n 40 /workspace/archivio.log | cut -c1-300
echo "--- stato locale"; cat /workspace/.surrexi-volume.json; echo
echo "--- esempi"; ls -la /workspace/esempi-enigmi.jsonl; wc -l /workspace/esempi-enigmi.jsonl; tail -n 5 /workspace/esempi-hf.log 2>/dev/null
echo "--- py-spy"
V=/tmp/pyspy-venv; [ -x $V/bin/py-spy ] || { python3 -m venv $V && $V/bin/pip -q install py-spy; } >/dev/null 2>&1
$V/bin/py-spy dump --pid "$pid" --locals 2>&1 | grep -v -i -E 'token|authorization|bearer|hf_[A-Za-z0-9]{10}' | cut -c1-250 | head -150
echo "--- piano dal server (senza token)"
export SURREXI2_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI2_TOKEN=//p')
U=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI_ARCHIVIO_URL=//p'); export U
/var/lib/surrexi/gestione/venv/bin/python - <<'PY'
import json, os, urllib.request
base=(os.environ.get("U") or "https://aehtra.cindrime.eu/archivio-istanze/").rstrip("/")+"/"
r=urllib.request.Request(base+"piano",data=json.dumps({"azione":"leggi"}).encode(),headers={"Authorization":"Bearer "+os.environ["SURREXI2_TOKEN"],"Content-Type":"application/json","User-Agent":"Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0"})
p=json.load(urllib.request.urlopen(r,timeout=30)); hf=p.pop("hf",{}) or {}
print(json.dumps(p,default=str)); print("repo",hf.get("repo"),"cartella",hf.get("cartella"))
from huggingface_hub import HfApi
api=HfApi(token=hf["token"])
for c in api.list_repo_commits(hf["repo"],repo_type="dataset")[:8]: print("commit",c.created_at,c.commit_id[:10],c.title[:80])
PY
echo "--- conteggio file da salvare (approssimativo)"
cd /workspace && find . -type f -not -path './cache-huggingface/*' -not -path './flux/modelli/*' -not -path './flux/venv/*' -not -path './video/modelli/*' -not -path './video/venv/*' -not -path './mira-significato/hf/*' -not -path './mira-significato/venv*' -not -path './aehtra/venv-*' -not -path '*/.cache/*' -not -path '*/__pycache__/*' -not -path '*/.git/*' 2>/dev/null | awk -F/ '{print $2}' | sort | uniq -c | sort -rn | head -25
du -sh --exclude=cache-huggingface --exclude=flux --exclude=video /workspace 2>/dev/null
