#!/usr/bin/env bash
# Rimette in piedi il servizio immagini (8020) se è giù e mostra perché si è fermato (memoria?).
set +e
echo "--- 8020 prima"; ss -ltn | grep ':8020 ' || echo "giù"
if ! ss -ltn | grep -q ':8020 '; then
  cd /workspace/flux/app
  U2NET_HOME=/workspace/flux/modelli/rembg FLUX_CORE=2 HF_HUB_OFFLINE=1 OMP_NUM_THREADS=2 MKL_NUM_THREADS=2 nohup setsid nice -n 19 ../venv/bin/python3 -m uvicorn mira_immagini:app --host 127.0.0.1 --port 8020 \
    >> /workspace/flux/log/servizio.log 2>&1 < /dev/null &
  for i in $(seq 30); do curl -sf -m 3 127.0.0.1:8020/stato >/dev/null && break; sleep 2; done
fi
curl -s -m 5 127.0.0.1:8020/stato; echo
echo "--- memoria"; free -g; cat /sys/fs/cgroup/memory.max 2>/dev/null; cat /sys/fs/cgroup/memory.events 2>/dev/null
echo "--- oom"; journalctl -k --no-pager --since '-40min' 2>/dev/null | grep -i -E 'oom|killed process' | tail -8 | cut -c1-250
dmesg 2>/dev/null | grep -i -E 'oom|killed process' | tail -5 | cut -c1-250
echo "--- processi per RAM"; ps -eo pid,rss,args --sort=-rss | head -8 | cut -c1-160
echo "--- GPU"; nvidia-smi --query-compute-apps=pid,used_memory --format=csv,noheader | while IFS=, read -r p m; do echo "$m $(ps -o args= -p $p | cut -c1-100)"; done
echo "--- log servizio"; grep -a -v 'GET /stato' /workspace/flux/log/servizio.log | tail -n 25 | cut -c1-250
