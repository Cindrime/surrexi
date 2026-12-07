#!/usr/bin/env bash
# Prova dopo il riavvio: token del gateway, immagine e video in loop (locale e pubblico, con curl).
set -uo pipefail
echo "inizio $(date -u)"
g=$(ss -ltnp | sed -n 's/.*:8000 .*pid=\([0-9]*\).*/\1/p' | head -1)
TOKEN=$(tr '\0' '\n' < /proc/$g/environ | sed -n 's/^SURREXI2_TOKEN=//p')
echo "gateway pid $g · token presente: ${#TOKEN} caratteri"
for U in http://127.0.0.1:8000 https://5qbvdn14-8000.thundercompute.net; do
  curl -s -m 200 -X POST $U/v1/surrexi2/immagini -H "x-surrexi2-token: $TOKEN" -H 'content-type: application/json' \
    -d '{"prompt":"a small golden star, game icon, black background","riscrivi":false,"larghezza":512,"altezza":512}' -o /tmp/p.json -w "immagine $U HTTP %{http_code} %{time_total}s\n"
  head -c 160 /tmp/p.json | grep -v immagine; echo
done
cd /workspace/flux/prove/studio2
python3 - > /tmp/corpo.json <<'PY'
import base64, io, json
from PIL import Image
im = Image.open("sfondo.jpg").convert("RGB").resize((576, 1024)); b = io.BytesIO(); im.save(b, "JPEG", quality=92)
print(json.dumps({"prompt": "Subtle ambient loop of the same picture: only small natural motion (falling snow, twinkling stars, soft shimmer, drifting mist). Every object keeps exactly the same size, shape and position, nothing grows or zooms, static camera, no camera movement, no new objects, no text",
  "riscrivi": False, "immagine": base64.b64encode(b.getvalue()).decode(), "larghezza": 576, "altezza": 1024, "secondi": 2.5, "ciclo": True, "qualita": 5}))
PY
U=https://5qbvdn14-8000.thundercompute.net/v1/surrexi2/video
curl -s -m 60 -X POST $U -H "x-surrexi2-token: $TOKEN" -H 'content-type: application/json' --data-binary @/tmp/corpo.json -o /tmp/v.json -w "video pubblico HTTP %{http_code}\n"
lav=$(python3 -c "import json;print(json.load(open('/tmp/v.json')).get('lavoro',''))"); head -c 200 /tmp/v.json; echo
t0=$(date +%s)
for i in $(seq 60); do
  [[ -z $lav ]] && break
  sleep 15
  curl -s -m 60 -X POST $U -H "x-surrexi2-token: $TOKEN" -H 'content-type: application/json' -d "{\"lavoro\":\"$lav\"}" -o /tmp/v.json -w "%{http_code} "
  python3 -c "import json,sys;j=json.load(open('/tmp/v.json'));sys.exit(0 if 'video' in j else 1)" && break
done
echo
python3 - "$t0" <<'PY'
import json, base64, sys, time
j = json.load(open("/tmp/v.json"))
if "video" in j:
    v = base64.b64decode(j["video"]); open("/workspace/flux/prove/studio2/ciclo.mp4", "wb").write(v)
    print("video ciclo pronto in", int(time.time()) - int(sys.argv[1]), "s,", len(v) // 1024, "KB")
    print("VIDEO ciclo", j["video"])
else:
    print("video ERRORE", str(j)[:300])
PY
echo "fine $(date -u)"
