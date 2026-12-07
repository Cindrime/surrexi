#!/usr/bin/env bash
# Studio fase 2: rifà il video d'esempio (sfondo animato LTX) dall'immagine già pronta, con diagnosi del
# servizio video se il lavoro sparisce; poi prova la skin di Nyx a forza 0.8. Non riavvia nulla.
set -uo pipefail
echo "inizio $(date -u)"
echo "--- 8021"; curl -s -m 5 127.0.0.1:8021/stato; echo
ps -eo pid,etimes,args | grep -E 'mira_video|uvicorn' | grep -v grep | cut -c1-150
cd /workspace/flux/prove/studio2
TOKEN=$(tr '\0' '\n' < /proc/$(ss -ltnp | sed -n 's/.*:8000 .*pid=\([0-9]*\).*/\1/p' | head -1)/environ | sed -n 's/^SURREXI2_TOKEN=//p')
timeout 1300 /workspace/flux/venv/bin/python3 - "$TOKEN" <<'PY'
import base64, json, sys, time, urllib.request, urllib.error, io
from PIL import Image
tok = sys.argv[1]
def post(via, corpo):
    r = urllib.request.Request("http://127.0.0.1:8000/v1/surrexi2/" + via, data=json.dumps(corpo).encode(),
                               headers={"content-type": "application/json", "x-surrexi2-token": tok}, method="POST")
    try:
        return json.loads(urllib.request.urlopen(r, timeout=400).read())
    except urllib.error.HTTPError as e:
        return {"errore": f"HTTP {e.code}: " + e.read().decode("utf-8", "replace")[:300]}
def lavora(via, corpo, chiave, pausa):
    j = post(via, corpo); print(via, "risposta", {k: v for k, v in j.items() if k != chiave}, flush=True)
    while chiave not in j and "lavoro" in j and not j.get("errore"):
        lav = j["lavoro"]; time.sleep(pausa); j = post(via, {"lavoro": lav})
        if "errore" in j or chiave not in j: print(time.strftime("%H:%M:%S"), {k: v for k, v in j.items() if k != chiave}, flush=True)
        if "errore" in j and "404" in j["errore"]:
            try: print("lavoro sul servizio:", urllib.request.urlopen("http://127.0.0.1:8021/lavori/" + lav, timeout=10).status)
            except Exception as e: print("lavoro sul servizio:", e)
    if chiave not in j: raise RuntimeError(str(j)[:300])
    return base64.b64decode(j[chiave])
t0 = time.time()
im = Image.open("sfondo.jpg").convert("RGB").resize((576, 1024)); buf = io.BytesIO(); im.save(buf, "JPEG", quality=92)
try:
    video = lavora("video", {"prompt": "Gentle seamless ambient loop: snow falls slowly, the glowing star softly pulses, golden constellations twinkle, "
        "light ripples on the frozen lake, static camera, no camera movement, no new objects", "riscrivi": False,
        "immagine": base64.b64encode(buf.getvalue()).decode(), "larghezza": 576, "altezza": 1024, "secondi": 4}, "video", 15)
    open("animato.mp4", "wb").write(video)
    print("video pronto in", round(time.time() - t0), "s,", len(video) // 1024, "KB", flush=True)
    print("VIDEO animato", base64.b64encode(video).decode(), flush=True)
except Exception as e:
    print("video ERRORE", e, flush=True)
o = Image.open("../studio/nyx_base.png").convert("RGBA")
f = Image.new("RGB", o.size, (11, 10, 28)); f.paste(o, mask=o.split()[-1])
b = io.BytesIO(); f.save(b, "PNG")
try:
    s = lavora("immagini", {"prompt": "Nyx, mysterious young woman with long wavy silver-lavender hair, violet eyes, gold circlet with a violet gem on the forehead, ornate gold necklace, golden halo disc behind her head, painterly fantasy portrait, same face and pose, now wearing a red Christmas hood trimmed with white fur, falling snowflakes",
        "riscrivi": False, "larghezza": 1024, "altezza": 1024, "trasparente": True, "base": base64.b64encode(b.getvalue()).decode(), "forza": 0.8}, "immagine", 8)
    open("skin_0.8.png", "wb").write(s)
    t = Image.open(io.BytesIO(s)); t.thumbnail((320, 320)); bb = io.BytesIO(); t.save(bb, "PNG")
    print("IMG skin_0.8", base64.b64encode(bb.getvalue()).decode(), flush=True)
except Exception as e:
    print("skin ERRORE", e, flush=True)
PY
echo "--- log video"; ls -t /workspace/video/*.log /workspace/video/log/*.log 2>/dev/null | head -2 | while read -r f; do echo "$f"; grep -a -v 'GET /stato' "$f" | tail -n 15 | cut -c1-220; done
echo "fine $(date -u)"
