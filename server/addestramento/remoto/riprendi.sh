#!/bin/bash
# Fine addestramento (o pausa del ciclo): riprende tutto quello che ferma.sh ha fermato.
# llama-server riparte da solo appena il suo ciclo di riavvio riprende (A100: surrexi2_avvio.sh, 15 s).
# Sulla A6000 i llama-server sono chiusi: si rilanciano con le righe «chiuso-llama» salvate.
set -u
F=/workspace/mira-addestramento/fermati.txt
pkill -f "addestra_mira.py|valuta_mira.py" 2>/dev/null; sleep 5
grep '^stop ' $F | while read -r _ pid _; do kill -CONT $pid 2>/dev/null && echo "ripreso $pid"; done
if ! pgrep -f surrexi2_avvio.sh >/dev/null; then   # macchina senza ciclo di riavvio (A6000): rilancio a mano
  grep '^chiuso-llama ' $F | cut -d' ' -f2- | while read -r riga; do nohup setsid $riga >/dev/null 2>&1 < /dev/null & echo "rilanciato llama"; done
fi
grep '^pausa-enigmi ' $F | while read -r _ dir; do rm -f $dir/PAUSA_ENIGMI; done
sleep 60; curl -s -m 5 127.0.0.1:8086/health; echo
