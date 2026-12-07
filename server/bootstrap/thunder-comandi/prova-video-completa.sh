#!/usr/bin/env bash
# Prova un video come il telefono: richiesta in italiano (riscritta da Mira) all'indirizzo pubblico Thunder,
# poi richiamo del lavoro ogni 20 s fino al mp4. Log in /workspace/video/log/prova-completa.log.
set -uo pipefail
exec >>/workspace/video/log/prova-completa.log 2>&1
echo "=== prova $(date -u)"
sleep 40   # lascia ripartire il servizio video
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
TOK=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI2_TOKEN=//p')
curl -s -m 5 127.0.0.1:8021/stato; echo
corpo='{"prompt":"Fammi un video di un faro sul mare in tempesta di notte, con le onde che si infrangono","larghezza":1280,"altezza":704,"secondi":5}'
t0=$(date +%s)
for i in $(seq 60); do
  curl -s -m 190 -o /tmp/pv.json -w "giro $i http=%{http_code} byte=%{size_download} tempo=%{time_total}s\n" \
    -H "x-surrexi2-token: $TOK" -H 'content-type: application/json' -d "$corpo" https://5qbvdn14-8000.thundercompute.net/v1/surrexi2/video
  lav=$(python3 -c 'import json;d=json.load(open("/tmp/pv.json"));print("" if "video" in d else (d.get("lavoro") or ""))' 2>/dev/null)
  [[ -z $lav ]] && break
  head -c 200 /tmp/pv.json; echo
  corpo="{\"lavoro\":\"$lav\"}"; sleep 20
done
echo "totale $(( $(date +%s) - t0 ))s"
python3 -c 'import json,base64;d=json.load(open("/tmp/pv.json"));v=base64.b64decode(d["video"]);open("/workspace/video/log/prova-completa.mp4","wb").write(v);print("VIDEO OK", len(v), "byte, inizio", v[4:8])' 2>&1 || head -c 400 /tmp/pv.json
journalctl --no-pager --since '-10min' 2>/dev/null | grep -a 'video richiesto' | tail -n 2 | cut -c1-1200
curl -s -m 5 127.0.0.1:8021/stato; echo
echo "fine $(date -u)"
