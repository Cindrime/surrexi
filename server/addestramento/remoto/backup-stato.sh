#!/bin/bash
# Sola lettura: perché il backup di Mira su Hugging Face non si aggiorna.
P=$(pgrep -f archivio-agent.py | head -1)
echo "--- archivio.log modificato: $(date -u -r /workspace/archivio.log +%F_%T) UTC, ora $(date -u +%F_%T)"
grep -aE "attesa|Errore|Error|Traceback|errore" /workspace/archivio.log | tail -8 | cut -c1-300
echo "--- processo $P"; ps -o pid,etime,stat,pcpu,args -p $P | cut -c1-150; cat /proc/$P/wchan; echo
ls /proc/$P/task | wc -l; ss -tnp 2>/dev/null | grep "pid=$P" | head -5
