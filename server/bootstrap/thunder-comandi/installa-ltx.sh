#!/usr/bin/env bash
# Installa LTX-Video sulla A100 dal ramo di lavoro (commit cffe7f52f97b611a545a2381b13129a417a4e800) e avvia il servizio video 8021.
# Toglie i pesi di Wan (decisione di Andrei 6/12). Log in /workspace/video/log/installa-ltx.log.
set -uo pipefail
mkdir -p /workspace/video/log
exec >>/workspace/video/log/installa-ltx.log 2>&1
echo "=== inizio $(date -u)"
d=$(mktemp -d)
for f in mira_video.py video_avvia.sh; do
  curl -fsSL "https://raw.githubusercontent.com/Cindrime/surrexi/cffe7f52f97b611a545a2381b13129a417a4e800/server/pubblico/pod/$f" -o "$d/$f" || exit 1
done
pid=$(ss -ltnp | sed -n 's/.*:8021 .*pid=\([0-9]*\).*/\1/p' | head -1); [[ -n $pid ]] && kill "$pid"
g=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export $(tr '\0' '\n' < /proc/$g/environ | grep -E '^(SURREXI_THUNDER_PATH|SURREXI_SCHEDA_GRANDE|SURREXI_PROFILO|HF_TOKEN)=' | xargs)
export SURREXI_SCHEDA_GRANDE=1
echo "profilo $SURREXI_PROFILO thunder ${SURREXI_THUNDER_PATH:+si}"
bash "$d/video_avvia.sh"
echo "video_avvia finito $(date -u)"; du -sh /workspace/video/modelli/* 2>/dev/null; df -h /workspace | tail -1
sleep 20; curl -s -m 5 127.0.0.1:8021/stato; echo; echo "=== fine $(date -u)"
