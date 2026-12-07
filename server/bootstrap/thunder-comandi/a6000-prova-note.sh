#!/usr/bin/env bash
# Prova: Mira segue la nota dell'admin quando rifà un solo indizio? Lavora su copie, non manda niente al server.
set -uo pipefail
D=/workspace/prova_note; mkdir -p $D; cd $D || exit 0
R=https://raw.githubusercontent.com/Cindrime/Affinity/91b7fa6b2b663d2069940390204a3d532aa5da4d
for f in enigmi_v2.py rifai_enigmi.py prova_note.py; do curl -sfL -o $f "$R/strumenti/mira/$f"; done
set -a; . /etc/allusive-enigmi.env; set +a
export MIRA_URL=http://127.0.0.1:8087/v1/chat/completions ENIGMI_V2_VELOCE=1 ENIGMI_V2_AVANZAMENTO=$D/avanz.json
pkill -f prova_note.py; sleep 2
nohup python3 prova_note.py > /workspace/lavoro/rifai_prova_note.log 2>&1 &
echo "=== prova note avviata $(date -u)" >> /workspace/a6000.log
