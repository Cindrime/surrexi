#!/bin/bash
D=/workspace/mira-addestramento; g=$(ls -td $D/giri/* | head -1)
echo "== $(hostname) $(date -u +%T) $g"; pgrep -af "ciclo.sh|addestra_mira|valuta_mira" | grep -v pgrep | cut -c1-100
tail -n 6 $D/riparti7.sh.log | sed 's/token/tk/g'
tail -n 12 $g/addestra.log | sed 's/token/tk/g' | cut -c1-300
ls -la $g/adattatore; cat $g/tentativi; tail -n4 $g/valuta.log 2>/dev/null | cut -c1-300; cat $g/valutazione.json 2>/dev/null | head -c 500
