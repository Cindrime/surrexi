#!/usr/bin/env bash
# Prova un video vero con LTX-Video: aggiorna e riavvia il servizio 8021, poi un video direttamente sul
# gateway e uno dall'indirizzo pubblico che usa il server. Log in /workspace/video/log/prova-video.log.
set -uo pipefail
exec >>/workspace/video/log/prova-video.log 2>&1
echo "=== prova $(date -u)"
rm -rf /workspace/video/modelli/ltxv-13b-distilled/vae/{scheduler,text_encoder,tokenizer,transformer,model_index.json}
curl -fsSL "https://raw.githubusercontent.com/Cindrime/surrexi/67cfd2a68a0f3984b040d5de984bdd3800a191aa/server/pubblico/pod/mira_video.py" -o /tmp/mv.py &&
  python3 -m py_compile /tmp/mv.py && cp -f /tmp/mv.py /workspace/video/app/mira_video.py
p=$(ss -ltnp | sed -n 's/.*:8021 .*pid=\([0-9]*\).*/\1/p' | head -1); [[ -n $p ]] && kill "$p" && sleep 8
(cd /workspace/video/app && HF_HUB_OFFLINE=1 nohup setsid nice -n 19 ../venv/bin/python3 -m uvicorn mira_video:app --host 127.0.0.1 --port 8021 \
  >> /workspace/video/log/servizio.log 2>&1 < /dev/null &)
sleep 20; curl -s -m 5 127.0.0.1:8021/stato; echo
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
TOK=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^SURREXI2_TOKEN=//p')
prova() {  # $1 base url, $2 etichetta
  local corpo='{"prompt":"a red fox walking through fresh snow in a forest, cinematic","riscrivi":false,"secondi":5}' t0=$(date +%s) i
  for i in $(seq 120); do
    curl -s -m 200 -o /tmp/v.json -w "$2 http=%{http_code} byte=%{size_download} tempo=%{time_total}s\n" \
      -H "x-surrexi2-token: $TOK" -H 'content-type: application/json' -d "$corpo" "$1/v1/surrexi2/video" | grep -v 'http=202'
    lav=$(python3 -c 'import json;d=json.load(open("/tmp/v.json"));print(d.get("lavoro") or "")' 2>/dev/null)
    [[ -z $lav ]] && break
    corpo="{\"lavoro\":\"$lav\"}"; sleep 10
  done
  echo "$2 totale $(( $(date +%s) - t0 ))s"; python3 -c 'import json;d=json.load(open("/tmp/v.json"));print({k:(len(v) if k=="video" else v) for k,v in d.items()})' 2>&1 | head -c 400; echo
}
prova http://127.0.0.1:8000 locale
prova https://5qbvdn14-8000.thundercompute.net pubblico
ls -la /workspace/video/uscite/ 2>&1 | tail -3; du -sh /workspace/video/modelli/ltxv-13b-distilled/* | sort -h | tail -8; df -h /workspace | tail -1
grep -a -iE 'LTX|video [0-9]|memoria|Error|Traceback' /workspace/video/log/servizio.log | tail -n 15 | cut -c1-300
nvidia-smi --query-gpu=memory.used --format=csv,noheader; free -g | sed -n 2p
echo "=== fine $(date -u)"
