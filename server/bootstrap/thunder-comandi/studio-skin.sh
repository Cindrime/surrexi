#!/usr/bin/env bash
# PR surrexi 38: aggiorna SOLO il servizio immagini (8020) alla correzione img2img e prova le skin di Nyx.
# Prima aspetta che non ci siano video o immagini in corso. Gateway e llama-server NON vengono toccati.
set -uo pipefail
rev=a2849b92da6034868cbe89996cb31a15a2a4e610
raw=https://raw.githubusercontent.com/Cindrime/surrexi/$rev/server/pubblico/pod
echo "inizio $(date -u)"
curl -fsSL "$raw/mira_immagini.py" -o /tmp/studio_mira_immagini.py && python3 -m py_compile /tmp/studio_mira_immagini.py || { echo "download fallito"; exit 1; }
grep -q 'FluxImg2ImgPipeline(' /tmp/studio_mira_immagini.py || { echo "file senza correzione"; exit 1; }
occupato() {
  python3 - <<'PY'
import json, time, urllib.request
def get(u):
    try: return json.loads(urllib.request.urlopen(u, timeout=5).read())
    except Exception: return {}
i, v, ora = get("http://127.0.0.1:8020/stato"), get("http://127.0.0.1:8021/stato"), time.time()
motivi = []
if not v and urllib.request.urlopen: 
    import socket
    try: socket.create_connection(("127.0.0.1", 8021), 2).close(); motivi.append("video-non-risponde")
    except OSError: pass
if i.get("in_attesa_gpu") or ora - i.get("ultimo_uso", 0) < 90: motivi.append("immagine")
if v.get("in_coda") or v.get("in_attesa_gpu") or (v.get("sulla_gpu") and ora - v.get("ultimo_uso", 0) < 150): motivi.append("video")
print(" ".join(motivi))
PY
}
for i in $(seq 60); do
  m=$(occupato); [[ -z $m ]] && break
  echo "$(date -u +%T) in corso: $m, aspetto"; sleep 15
done
m=$(occupato); [[ -n $m ]] && { echo "ancora occupato ($m): non riavvio"; exit 0; }
echo "--- 8021 video"; curl -s -m 5 127.0.0.1:8021/stato; echo
if cmp -s /tmp/studio_mira_immagini.py /workspace/flux/app/mira_immagini.py && ss -ltn | grep -q ":8020 "; then echo "8020 già aggiornato: non lo riavvio"; else
echo "--- aggiorno 8020"
cp -f /tmp/studio_mira_immagini.py /workspace/flux/app/mira_immagini.py
cp -f /tmp/studio_mira_immagini.py /workspace/aehtra/script/mira_immagini.py
pid=$(ss -ltnp | sed -n 's/.*:8020 .*pid=\([0-9]*\).*/\1/p' | head -1)
[[ -n $pid ]] && kill "$pid" && sleep 6
cd /workspace/flux/app
U2NET_HOME=/workspace/flux/modelli/rembg FLUX_CORE=2 HF_HUB_OFFLINE=1 OMP_NUM_THREADS=2 MKL_NUM_THREADS=2 nohup setsid nice -n 19 ../venv/bin/python3 -m uvicorn mira_immagini:app --host 127.0.0.1 --port 8020 \
  >> /workspace/flux/log/servizio.log 2>&1 < /dev/null &
for i in $(seq 30); do curl -sf -m 3 127.0.0.1:8020/stato >/dev/null && break; sleep 2; done
fi
curl -s -m 5 127.0.0.1:8020/stato; echo
( for i in $(seq 120); do echo "RAM $(date -u +%T) $(free -g | awk '/Mem/{print $3"G usati, "$7"G disponibili"}') 8020=$(ps -o rss= -p $(ss -ltnp | sed -n 's/.*:8020 .*pid=\([0-9]*\).*/\1/p' | head -1) 2>/dev/null | awk '{print int($1/1048576)"G"}')"; sleep 10; done ) > /tmp/studio_ram.log 2>&1 &
mon=$!
mkdir -p /workspace/flux/prove/studio && cd /workspace/flux/prove/studio
[[ -f nyx_base.png ]] || curl -fsSL https://raw.githubusercontent.com/Cindrime/Affinity/main/apps/gioco/assets/grafica/personaggi/nyx_base.png -o nyx_base.png
TOKEN=$(tr '\0' '\n' < /proc/$(ss -ltnp | sed -n 's/.*:8000 .*pid=\([0-9]*\).*/\1/p' | head -1)/environ | sed -n 's/^SURREXI2_TOKEN=//p')
/workspace/flux/venv/bin/python3 - "$TOKEN" <<'PY'
import base64, json, sys, time, urllib.request, io
from PIL import Image
tok = sys.argv[1]
def post(corpo):
    r = urllib.request.Request("http://127.0.0.1:8000/v1/surrexi2/immagini", data=json.dumps(corpo).encode(),
                               headers={"content-type": "application/json", "x-surrexi2-token": tok}, method="POST")
    return json.loads(urllib.request.urlopen(r, timeout=400).read())
def chiedi(corpo, nome):
    t0 = time.time()
    try:
        j = post(corpo)
        while "lavoro" in j and "immagine" not in j and not j.get("errore"):
            time.sleep(10); j = post({"lavoro": j["lavoro"]})
    except Exception as e:
        print(nome, "ERRORE", e, flush=True); return
    if "immagine" not in j:
        print(nome, "ERRORE", str(j)[:300], flush=True); return
    b = base64.b64decode(j["immagine"]); im = Image.open(io.BytesIO(b))
    open(nome + ".png", "wb").write(b)
    print(nome, "formato", im.format, im.mode, im.size, "secondi", round(time.time() - t0), flush=True)
    im.thumbnail((320, 320)); buf = io.BytesIO(); im.save(buf, "PNG", optimize=True)
    print("IMG", nome, base64.b64encode(buf.getvalue()).decode(), flush=True)
o = Image.open("nyx_base.png").convert("RGBA")
f = Image.new("RGB", o.size, (11, 10, 28)); f.paste(o, mask=o.split()[-1])
buf = io.BytesIO(); f.save(buf, "PNG"); base = base64.b64encode(buf.getvalue()).decode()
o.thumbnail((320, 320)); b2 = io.BytesIO(); o.save(b2, "PNG", optimize=True)
print("IMG originale", base64.b64encode(b2.getvalue()).decode(), flush=True)
for forza in (0.8, 0.82):
    chiedi({"prompt": "Nyx, mysterious young woman with long wavy silver-lavender hair, violet eyes, gold circlet with a violet gem on the forehead, ornate gold necklace, golden halo disc behind her head, painterly fantasy portrait, same face and pose, now wearing a red Christmas hood trimmed with white fur, falling snowflakes",
            "riscrivi": False, "larghezza": 1024, "altezza": 1024, "trasparente": True, "base": base, "forza": forza}, f"skin_{forza}")
PY
kill $mon 2>/dev/null
echo "--- RAM durante la prova"; cat /tmp/studio_ram.log
curl -s -m 5 127.0.0.1:8020/stato; echo
curl -s -m 5 127.0.0.1:8086/health; echo " (llama-server)"
grep -a -E 'Traceback|Error|Killed' /workspace/flux/log/servizio.log | tail -n 6 | cut -c1-250
echo "fine $(date -u)"
