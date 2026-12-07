#!/bin/bash
D=/workspace/mira-addestramento
ls -la $D $D/prova | cut -c1-150
for f in $D/riparti3.sh.log $D/prova/grezzo-*.log; do echo "=== $f"; grep -vE "^\s*\^|FP8 quantized|use_cache" $f | tail -14 | cut -c1-300; done
ps -eo pid,stat,etime,args | grep -E "addestra|ciclo|riparti|prepara" | grep -v grep | cut -c1-200
