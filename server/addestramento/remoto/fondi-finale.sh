#!/bin/bash
# Aspetta la fine del giro a100-022 (addestramento+valutazione), poi fonde l'ultimo A100 promosso con a6000-006.
cd /workspace/allusive
D=/workspace/mira-addestramento
while pgrep -f "rifai-022.sh|addestra_mira.py|valuta_mira.py" >/dev/null; do sleep 30; done
echo "giro 22 finito $(date -u +%T): $(cat $D/giri/a100-022/valutazione.json 2>/dev/null)"
df -h /workspace | tail -1
bash $D/codice/remoto/fondi_e_converti.sh $D/da-xzhedmzm/tutto/workspace/mira-addestramento/giri/a6000-006/adattatore
echo "FUSIONE FINITA $(date -u +%T)"; df -h /workspace | tail -1
