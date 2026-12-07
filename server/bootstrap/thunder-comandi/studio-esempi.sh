#!/usr/bin/env bash
# Studio fase 2: esempi per il negozio di Allusive (sfondo del profilo, ritratto, sfondo animato con LTX).
# Passa dal gateway come farà il pannello: le immagini e i video aspettano in coda il loro turno, non riavvia nulla.
set -uo pipefail
echo "inizio $(date -u)"
mkdir -p /workspace/flux/prove/studio2 && cd /workspace/flux/prove/studio2
TOKEN=$(tr '\0' '\n' < /proc/$(ss -ltnp | sed -n 's/.*:8000 .*pid=\([0-9]*\).*/\1/p' | head -1)/environ | sed -n 's/^SURREXI2_TOKEN=//p')
timeout 1400 /workspace/flux/venv/bin/python3 - "$TOKEN" <<'PY'
import base64, json, sys, time, urllib.request, io, subprocess
from PIL import Image
tok = sys.argv[1]
def post(via, corpo):
    r = urllib.request.Request("http://127.0.0.1:8000/v1/surrexi2/" + via, data=json.dumps(corpo).encode(),
                               headers={"content-type": "application/json", "x-surrexi2-token": tok}, method="POST")
    return json.loads(urllib.request.urlopen(r, timeout=400).read())
def lavora(via, corpo, chiave, pausa):
    j = post(via, corpo)
    while chiave not in j and "lavoro" in j and not j.get("errore"):
        time.sleep(pausa); j = post(via, {"lavoro": j["lavoro"]})
    if chiave not in j: raise RuntimeError(str(j)[:300])
    return base64.b64decode(j[chiave])
def mostra(nome, b, lato=360):
    im = Image.open(io.BytesIO(b)); im.thumbnail((lato, lato)); buf = io.BytesIO(); im.convert("RGB").save(buf, "JPEG", quality=85)
    print("IMG", nome, base64.b64encode(buf.getvalue()).decode(), flush=True)
t0 = time.time()
sfondo = lavora("immagini", {"prompt": "Vertical phone wallpaper for a cosmic word-puzzle game profile: a snowy night sky over a frozen crystal lake, "
    "a huge glowing violet nebula shaped like a Christmas star, tiny golden constellations linking like a word web, gentle falling snow, "
    "deep indigo and violet palette with warm gold highlights, painterly fantasy illustration, calm empty lower third, no text, no letters, no people",
    "riscrivi": False, "larghezza": 720, "altezza": 1280}, "immagine", 8)
open("sfondo.jpg", "wb").write(sfondo); mostra("sfondo", sfondo, 480)
print("sfondo pronto in", round(time.time() - t0), "s,", len(sfondo) // 1024, "KB", flush=True)
t0 = time.time()
ritratto = lavora("immagini", {"prompt": "Square avatar portrait for a cosmic puzzle game: a small fox spirit made of starlight wearing a tiny wizard hat with constellations, "
    "sitting on a crescent moon, centered, deep indigo background with violet glow and gold sparkles, polished 3D painterly render, no text",
    "riscrivi": False, "larghezza": 1024, "altezza": 1024}, "immagine", 8)
open("ritratto.jpg", "wb").write(ritratto); mostra("ritratto", ritratto)
print("ritratto pronto in", round(time.time() - t0), "s", flush=True)
t0 = time.time()
im = Image.open(io.BytesIO(sfondo)).convert("RGB").resize((576, 1024)); buf = io.BytesIO(); im.save(buf, "JPEG", quality=92)
try:
    video = lavora("video", {"prompt": "Gentle seamless ambient loop: snow falls slowly, the violet nebula star softly pulses and swirls, golden constellations twinkle, "
        "light ripples on the frozen lake, static camera, no camera movement", "riscrivi": False,
        "immagine": base64.b64encode(buf.getvalue()).decode(), "larghezza": 576, "altezza": 1024, "secondi": 4}, "video", 20)
    open("animato.mp4", "wb").write(video)
    print("video pronto in", round(time.time() - t0), "s,", len(video) // 1024, "KB", flush=True)
    print("VIDEO animato", base64.b64encode(video).decode(), flush=True)
except Exception as e:
    print("video ERRORE", e, flush=True)
PY
ls -la /workspace/flux/prove/studio2
curl -s -m 5 127.0.0.1:8086/health; echo " (llama-server)"
echo "fine $(date -u)"
