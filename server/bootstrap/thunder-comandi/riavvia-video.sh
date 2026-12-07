#!/usr/bin/env bash
# Aggiorna mira_video.py sulla A100 e riavvia solo il servizio video (porta 8021).
# Mira, immagini e il resto non vengono toccati. Log in /workspace/video/log/riavvio.log.
set -uo pipefail
exec >>/workspace/video/log/riavvio.log 2>&1
echo "inizio $(date -u)"
rev=2345ead5ebf996f834ba73d719eb7d3336e7da82
curl -fsSL "https://raw.githubusercontent.com/Cindrime/surrexi/$rev/server/pubblico/pod/mira_video.py" -o /tmp/mira_video.py || exit 1
python3 -m py_compile /tmp/mira_video.py || exit 1
cp -f /tmp/mira_video.py /workspace/video/app/mira_video.py
for d in /workspace/aehtra/script; do [[ -f $d/mira_video.py ]] && cp -f /tmp/mira_video.py $d/mira_video.py; done
pid=$(ss -ltnp | sed -n 's/.*:8021 .*pid=\([0-9]*\).*/\1/p' | head -1)
[[ -n $pid ]] && kill "$pid" && sleep 10
cd /workspace/video/app
# Niente HF_HUB_OFFLINE: transformers scarica un kernel (kernels-community/activation).
nohup setsid nice -n 19 ../venv/bin/python3 -m uvicorn mira_video:app --host 127.0.0.1 --port 8021 \
  >> /workspace/video/log/servizio.log 2>&1 < /dev/null &
for i in $(seq 30); do sleep 2; curl -sf -m 3 127.0.0.1:8021/stato && break; done; echo
grep -c _riprendi_coda /workspace/video/app/mira_video.py
echo "fine $(date -u)"
