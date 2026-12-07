#!/bin/bash
# Macchina già fermata con la vecchia ferma.sh: sospende anche il guardiano produzioni (riprendi.sh lo riprende).
F=/workspace/mira-addestramento/fermati.txt
for pid in $(pgrep -f "guardiano_produzione|rivedi_casi|allusive-detective|detective_v|enigmi_v2"); do
  grep -q "^stop $pid " $F || { kill -STOP $pid && echo "stop $pid $(tr '\0' ' ' < /proc/$pid/cmdline | cut -c1-120)" >> $F; }
done
cat $F
echo "--- processi che usano CPU"; ps -eo pid,stat,pcpu,rss,etime,args --sort=-pcpu | head -15 | cut -c1-170
bash /workspace/mira-addestramento/codice/remoto/stato.sh
