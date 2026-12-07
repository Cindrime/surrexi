#!/usr/bin/env bash
# Verifica di immagini e video del gioco (7/12): cosa pubblica il Worker di Allusive, e il percorso
# che usa il Worker (indirizzo pubblico della A100). Non riavvia nulla.
set -uo pipefail
echo "inizio $(date -u)"
W=https://affinity.sascau1607.workers.dev
echo "--- manifesto pubblico"
curl -s -m 20 $W/api/aspetto -o /tmp/ver_man.json -w "HTTP %{http_code}\n"
python3 - <<'PY'
import json
m = json.load(open("/tmp/ver_man.json"))
print("versione", m.get("versione"), "· immagini cambiate", len(m.get("immagini") or {}), "· temi", len(m.get("temi") or {}) if isinstance(m.get("temi"), (dict, list)) else m.get("temi"))
for k, v in (m.get("premi") or {}).items():
    print("premio", k, v.get("tipo"), v.get("stato"), "img", v.get("img"), "video", v.get("video"), "prezzo", v.get("prezzo"))
for k, v in (m.get("bundle") or {}).items(): print("bundle", k, v.get("stato"), v.get("img"))
imps = [v.get("img") for v in (m.get("premi") or {}).values() if v.get("img")] + [v.get("video") for v in (m.get("premi") or {}).values() if v.get("video")]
open("/tmp/ver_imps", "w").write("\n".join(imps))
PY
while read -r i; do [[ -n $i ]] && curl -s -m 20 -o /dev/null -w "file $i HTTP %{http_code} %{content_type} %{size_download} byte\n" $W/api/aspetto/img/$i; done < /tmp/ver_imps
echo "--- stato servizi"
curl -s -m 5 127.0.0.1:8020/stato; echo; curl -s -m 5 127.0.0.1:8021/stato; echo
ps -eo pid,etimes,args | grep -E 'uvicorn|llama-server' | grep -v grep | cut -c1-140
grep -c '"ciclo"' /workspace/aehtra/script/surrexi2_proxy_vision.py /workspace/video/app/mira_video.py
echo "--- percorso del Worker: indirizzo pubblico"
TOKEN=$(tr '\0' '\n' < /proc/$(ss -ltnp | sed -n 's/.*:8000 .*pid=\([0-9]*\).*/\1/p' | head -1)/environ | sed -n 's/^SURREXI2_TOKEN=//p')
curl -s -m 200 -X POST https://5qbvdn14-8000.thundercompute.net/v1/surrexi2/immagini -H "x-surrexi2-token: $TOKEN" -H 'content-type: application/json' \
  -d '{"prompt":"a round violet medal with a golden ribbon, game achievement icon, black background","riscrivi":false,"larghezza":512,"altezza":512,"trasparente":true}' \
  -o /tmp/ver_img.json -w "immagini pubbliche HTTP %{http_code} in %{time_total}s\n"
python3 -c "
import json; j=json.load(open('/tmp/ver_img.json')); print({k:(v if k!='immagine' else len(v)) for k,v in j.items()})"
echo "--- errori recenti del servizio immagini"
grep -a -E 'Traceback|Error|errore' /workspace/flux/log/servizio.log | tail -n 5 | cut -c1-200
echo "fine $(date -u)"
