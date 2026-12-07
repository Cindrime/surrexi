#!/usr/bin/env bash
# Pannello «Studio» di Allusive (PR surrexi 34): aggiorna il servizio immagini (porta 8020) e il gateway (8000)
# sulla A100, installa rembg e prova un premio trasparente e una skin. llama-server NON viene toccato.
set -uo pipefail
rev=e5d205ff734f4f45ab3626d07b47cb8ab2a93ffe
raw=https://raw.githubusercontent.com/Cindrime/surrexi/$rev/server/pubblico/pod
echo "inizio $(date -u)"
cd /tmp
for f in mira_immagini.py surrexi2_proxy_vision.py; do curl -fsSL "$raw/$f" -o /tmp/studio_$f && python3 -m py_compile /tmp/studio_$f || { echo "download $f fallito"; exit 1; }; done
echo "--- rembg"
/workspace/flux/venv/bin/python3 -c 'import rembg' 2>/dev/null || nice -n 19 /workspace/flux/venv/bin/pip install -q 'rembg[cpu]' 2>&1 | tail -3
U2NET_HOME=/workspace/flux/modelli/rembg nice -n 19 /workspace/flux/venv/bin/python3 -c 'from rembg import new_session; new_session("isnet-general-use"); print("rembg pronto")' 2>&1 | tail -2
/workspace/flux/venv/bin/python3 -c 'import diffusers, transformers, torch; print("ok librerie", diffusers.__version__, torch.__version__)' 2>&1 | tail -1
echo "--- servizio immagini 8020"
cp -f /tmp/studio_mira_immagini.py /workspace/flux/app/mira_immagini.py
cp -f /tmp/studio_mira_immagini.py /workspace/aehtra/script/mira_immagini.py
pid=$(ss -ltnp | sed -n 's/.*:8020 .*pid=\([0-9]*\).*/\1/p' | head -1)
[[ -n $pid ]] && kill "$pid" && sleep 6
cd /workspace/flux/app
U2NET_HOME=/workspace/flux/modelli/rembg FLUX_CORE=2 HF_HUB_OFFLINE=1 OMP_NUM_THREADS=2 MKL_NUM_THREADS=2 nohup setsid nice -n 19 ../venv/bin/python3 -m uvicorn mira_immagini:app --host 127.0.0.1 --port 8020 \
  >> /workspace/flux/log/servizio.log 2>&1 < /dev/null &
for i in $(seq 30); do curl -sf -m 3 127.0.0.1:8020/stato >/dev/null && break; sleep 2; done
curl -s -m 5 127.0.0.1:8020/stato; echo
echo "--- gateway 8000"
g=$(ss -ltnp | sed -n 's/.*:8000 .*pid=\([0-9]*\).*/\1/p' | head -1)
tr '\0' '\n' < /proc/$g/environ | grep -E '^(SURREXI_[A-Z_]*|HF_HOME|AEHTRA_[A-Z_]*|PATH)=' > /tmp/studio_env_gateway
cp -f /tmp/studio_surrexi2_proxy_vision.py /workspace/aehtra/script/surrexi2_proxy_vision.py
kill "$g"
ok=0
for i in $(seq 60); do sleep 3; curl -sf -m 3 127.0.0.1:8000/salute >/dev/null && { ok=1; break; }; done
if [[ $ok == 0 ]]; then
  echo "il gateway non è ripartito da solo: lo rilancio"
  cd /var/lib/surrexi/gestione && env $(grep -v '^PATH=' /tmp/studio_env_gateway | xargs) nohup setsid bash inferenza.sh >> /workspace/aehtra/surrexi2.log 2>&1 < /dev/null &
  for i in $(seq 60); do sleep 3; curl -sf -m 3 127.0.0.1:8000/salute >/dev/null && { ok=1; break; }; done
fi
echo "gateway attivo: $ok · file nuovo: $(grep -c '"base"' /workspace/aehtra/script/surrexi2_proxy_vision.py)"
curl -s -m 5 127.0.0.1:8086/health; echo " (llama-server)"
echo "--- prove"
mkdir -p /workspace/flux/prove/studio && cd /workspace/flux/prove/studio
curl -fsSL https://raw.githubusercontent.com/Cindrime/Affinity/main/apps/gioco/assets/grafica/personaggi/nyx_base.png -o nyx_base.png || echo "nyx non scaricata"
TOKEN=$(tr '\0' '\n' < /proc/$(ss -ltnp | sed -n 's/.*:8000 .*pid=\([0-9]*\).*/\1/p' | head -1)/environ | sed -n 's/^SURREXI2_TOKEN=//p')
/workspace/flux/venv/bin/python3 - "$TOKEN" <<'PY'
import base64, json, sys, time, urllib.request, io
from PIL import Image
tok = sys.argv[1]
STILE = ("Single centered object, full object visible with margin around it, isolated on a plain pure black background, "
         "polished 3D painterly render, deep indigo and violet with warm gold highlights, soft glow, crisp edges, no text, no letters, no numbers, no watermark.")
def chiedi(corpo, nome):
    t0 = time.time()
    r = urllib.request.Request("http://127.0.0.1:8000/v1/surrexi2/immagini", data=json.dumps(corpo).encode(),
                               headers={"content-type": "application/json", "x-surrexi2-token": tok}, method="POST")
    try:
        j = json.loads(urllib.request.urlopen(r, timeout=400).read())
    except Exception as e:
        print(nome, "ERRORE", e); return
    while "lavoro" in j and "immagine" not in j:
        time.sleep(10)
        r = urllib.request.Request("http://127.0.0.1:8000/v1/surrexi2/immagini", data=json.dumps({"lavoro": j["lavoro"]}).encode(),
                                   headers={"content-type": "application/json", "x-surrexi2-token": tok}, method="POST")
        j = json.loads(urllib.request.urlopen(r, timeout=400).read())
    b = base64.b64decode(j["immagine"])
    im = Image.open(io.BytesIO(b))
    open(nome + (".png" if b[:4] == b"\x89PNG" else ".jpg"), "wb").write(b)
    print(nome, "formato", im.format, im.mode, im.size, "secondi", round(time.time() - t0), flush=True)
    im.thumbnail((320, 320)); buf = io.BytesIO(); im.save(buf, "PNG", optimize=True)
    print("IMG", nome, base64.b64encode(buf.getvalue()).decode(), flush=True)
chiedi({"prompt": "an ornate two-handled cup trophy, game achievement icon: a crystal cup made of ice with a shining comet star above it. Radiant gold accents. " + STILE,
        "riscrivi": False, "larghezza": 1024, "altezza": 1024, "trasparente": True}, "coppa")
chiedi({"prompt": "a round medal with ribbon, game achievement icon: a silver medal with a crescent moon and snowflakes. Bright cyan accents. " + STILE,
        "riscrivi": False, "larghezza": 1024, "altezza": 1024, "trasparente": True}, "medaglia")
try:
    o = Image.open("nyx_base.png").convert("RGBA")
    f = Image.new("RGB", o.size, (11, 10, 28)); f.paste(o, mask=o.split()[-1])
    buf = io.BytesIO(); f.save(buf, "PNG")
    base = base64.b64encode(buf.getvalue()).decode()
    for forza in (0.45, 0.6):
        chiedi({"prompt": "Nyx, the same character with the same face, hair and pose, now: wearing a red Christmas hood trimmed with white fur, snowflakes",
                "riscrivi": False, "larghezza": 1024, "altezza": 1024, "trasparente": True, "base": base, "forza": forza}, f"skin_{forza}")
except FileNotFoundError:
    print("niente prova skin")
PY
curl -s -m 5 127.0.0.1:8020/stato; echo
grep -a -E 'immagine|Traceback|Error' /workspace/flux/log/servizio.log | tail -n 8 | cut -c1-250
echo "fine $(date -u)"
