#!/usr/bin/env bash
# A6000: ferma i lavori enigmi partiti mentre il motore non c'era (scartano parole per errori di rete).
exec >>/workspace/a6000.log 2>&1
for p in $(ps -eo pid,args | awk '$2=="python3" && ($3=="enigmi_v2.py" || $3=="rifai_enigmi.py") {print $1}'); do kill "$p" && echo "fermato $p"; done
