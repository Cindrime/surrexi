#!/usr/bin/env bash
# Aggiorna mira_video.py sulla A100 dal ramo di lavoro e riavvia solo il servizio video (porta 8021).
# Mira, immagini e il resto non vengono toccati. Log in /workspace/video/log/riavvio.log.
set -uo pipefail
exec >>/workspace/video/log/riavvio.log 2>&1
echo "inizio $(date -u)"
rev=4e43d2d24e74a6285ae620af5d18f12104f126c8
curl -fsSL "https://raw.githubusercontent.com/Cindrime/surrexi/$rev/server/pubblico/pod/mira_video.py" -o /tmp/mira_video.py || exit 1
python3 -m py_compile /tmp/mira_video.py || exit 1
for d in /workspace/video/app; do
  [[ -d $d ]] && cp -f /tmp/mira_video.py "$d/mira_video.py" && echo "aggiornato $d"; done
pid=$(ss -ltnp | sed -n 's/.*:8021 .*pid=\([0-9]*\).*/\1/p' | head -1)
[[ -n $pid ]] && kill "$pid" && sleep 8
cd /workspace/video/app
HF_HUB_OFFLINE=1 nohup setsid nice -n 19 ../venv/bin/python3 -m uvicorn mira_video:app --host 127.0.0.1 --port 8021 \
  >> /workspace/video/log/servizio.log 2>&1 < /dev/null &
sleep 15; curl -s -m 5 127.0.0.1:8021/stato; echo; echo "fine $(date -u)"
