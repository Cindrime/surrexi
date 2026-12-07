#!/usr/bin/env bash
# PR surrexi 43 (ok di Andrei 7/12): video «ciclo» per gli sfondi animati di Allusive.
# Aspetta che immagini e video siano fermi, aggiorna servizio video (8021) e gateway (8000), prova
# un video in loop dall'indirizzo pubblico. llama-server e gli enigmi in corso non si toccano.
set -uo pipefail
rev=51939e932f3e8f5d344125127ec53ce84778452c
raw=https://raw.githubusercontent.com/Cindrime/surrexi/$rev/server/pubblico/pod
echo "inizio $(date -u)"
for f in mira_video.py surrexi2_proxy_vision.py; do curl -fsSL "$raw/$f" -o /tmp/ciclo_$f && python3 -m py_compile /tmp/ciclo_$f || { echo "download $f fallito"; exit 1; }; done
occupato() {
  python3 - <<'PY'
import json, time, urllib.request
def get(u):
    try: return json.loads(urllib.request.urlopen(u, timeout=5).read())
    except Exception: return None
i, v, ora = get("http://127.0.0.1:8020/stato"), get("http://127.0.0.1:8021/stato"), time.time()
m = []
if i is None or i.get("in_attesa_gpu") or ora - i.get("ultimo_uso", 0) < 90: m.append("immagine")
if v is None or v.get("in_coda") or v.get("in_attesa_gpu") or ora - v.get("ultimo_uso", 0) < 150: m.append("video")
print(" ".join(m))
PY
}
for i in $(seq 60); do m=$(occupato); [[ -z $m ]] && break; echo "$(date -u +%T) in corso: $m"; sleep 15; done
m=$(occupato); [[ -n $m ]] && { echo "ancora occupato ($m): non aggiorno"; exit 0; }
echo "--- 8021"
cp -f /tmp/ciclo_mira_video.py /workspace/video/app/mira_video.py
[[ -f /workspace/aehtra/script/mira_video.py ]] && cp -f /tmp/ciclo_mira_video.py /workspace/aehtra/script/mira_video.py
pid=$(ss -ltnp | sed -n 's/.*:8021 .*pid=\([0-9]*\).*/\1/p' | head -1)
[[ -n $pid ]] && kill "$pid" && sleep 10
cd /workspace/video/app
nohup setsid nice -n 19 ../venv/bin/python3 -m uvicorn mira_video:app --host 127.0.0.1 --port 8021 >> /workspace/video/log/servizio.log 2>&1 < /dev/null &
for i in $(seq 30); do sleep 2; curl -sf -m 3 127.0.0.1:8021/stato && break; done; echo
echo "--- 8000"
cp -f /tmp/ciclo_surrexi2_proxy_vision.py /workspace/aehtra/script/surrexi2_proxy_vision.py
g=$(ss -ltnp | sed -n 's/.*:8000 .*pid=\([0-9]*\).*/\1/p' | head -1)
tr '\0' '\n' < /proc/$g/environ | grep -E '^(SURREXI_[A-Z_]*|SURREXI2_[A-Z_]*|HF_HOME|AEHTRA_[A-Z_]*)=' > /tmp/ciclo_env
kill "$g"; ok=0
for i in $(seq 60); do sleep 3; curl -sf -m 3 127.0.0.1:8000/salute >/dev/null && { ok=1; break; }; done
if [[ $ok == 0 ]]; then
  echo "il gateway non è ripartito da solo: lo rilancio"
  cd /var/lib/surrexi/gestione && env $(xargs < /tmp/ciclo_env) nohup setsid bash inferenza.sh >> /workspace/aehtra/surrexi2.log 2>&1 < /dev/null &
  for i in $(seq 60); do sleep 3; curl -sf -m 3 127.0.0.1:8000/salute >/dev/null && { ok=1; break; }; done
fi
echo "gateway attivo: $ok · ciclo nel gateway: $(grep -c '"ciclo"' /workspace/aehtra/script/surrexi2_proxy_vision.py)"
curl -s -m 5 127.0.0.1:8086/health; echo " (llama-server)"
cd /workspace/flux/prove/studio2
TOKEN=$(tr '\0' '\n' < /proc/$(ss -ltnp | sed -n 's/.*:8000 .*pid=\([0-9]*\).*/\1/p' | head -1)/environ | sed -n 's/^SURREXI2_TOKEN=//p')
timeout 900 /workspace/flux/venv/bin/python3 - "$TOKEN" <<'PY'
import base64, json, sys, time, urllib.request, urllib.error, io
from PIL import Image
tok = sys.argv[1]
U = "https://5qbvdn14-8000.thundercompute.net/v1/surrexi2/video"
def post(c):
    r = urllib.request.Request(U, data=json.dumps(c).encode(), headers={"content-type": "application/json", "x-surrexi2-token": tok}, method="POST")
    try: return json.loads(urllib.request.urlopen(r, timeout=400).read())
    except urllib.error.HTTPError as e: return {"errore": f"HTTP {e.code}"}
im = Image.open("sfondo.jpg").convert("RGB").resize((576, 1024)); buf = io.BytesIO(); im.save(buf, "JPEG", quality=92)
t0 = time.time()
j = post({"prompt": "Subtle ambient loop of the same picture: only small natural motion (falling snow, twinkling stars, soft shimmer, drifting mist). Every object keeps exactly the same size, shape and position, nothing grows or zooms, static camera, no camera movement, no new objects, no text",
          "riscrivi": False, "immagine": base64.b64encode(buf.getvalue()).decode(), "larghezza": 576, "altezza": 1024, "secondi": 2.5, "ciclo": True, "qualita": 5})
print("risposta", {k: v for k, v in j.items() if k != "video"}, flush=True)
while "video" not in j and "lavoro" in j and not j.get("errore"):
    time.sleep(15); j = post({"lavoro": j["lavoro"]})
if "video" in j:
    v = base64.b64decode(j["video"]); open("ciclo.mp4", "wb").write(v)
    print("video ciclo pronto in", round(time.time() - t0), "s,", len(v) // 1024, "KB", flush=True)
    print("VIDEO ciclo", base64.b64encode(v).decode(), flush=True)
else:
    print("video ERRORE", j)
PY
echo "fine $(date -u)"
