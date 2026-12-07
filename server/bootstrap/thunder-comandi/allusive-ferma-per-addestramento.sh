#!/usr/bin/env bash
# Allusive: lascia Mira libera per l'addestramento delle 17:30 italiane (16:30 UTC).
# Lascia finire il caso Detective in corso ma non ne fa partire altri; alle 16:15 UTC ferma comunque i lavori Detective
# (solo i processi Detective di questa chat, mai llama-server né gli enigmi). Poi raccoglie gli esempi aggiornati.
exec >>/workspace/allusive-detective.log 2>&1
echo "=== ferma per addestramento: avvio $(date -u)"
ps -eo pid,args | grep '[a]llusive-detective-serie3.sh' | awk '{print $1}' | xargs -r kill
echo "serie3 fermata: nessun caso nuovo partirà"
limite=$(date -u -d 'today 16:15' +%s)
while pgrep -f 'detective_v4.py parole|detective_en.py' >/dev/null; do
  if [ "$(date -u +%s)" -ge "$limite" ]; then
    echo "16:15 UTC: fermo il caso ancora in corso"
    ps -eo pid,args | grep -E '[d]etective_v4.py parole|[d]etective_en.py' | awk '{print $1}' | xargs -r kill
    break
  fi
  sleep 30
done
cd /workspace/allusive/lavoro
for n in v11 v12; do
  [ -f casi_$n.json ] && [ ! -f detective_${n}_caso.json ] && [ -f detective_v4_avanzamento.json ] && cp -p detective_v4_avanzamento.json detective_${n}_caso.json
done
echo "lavori Detective finiti $(date -u)"
bash /tmp/allusive-esempi-detective.sh 2>/dev/null || echo "raccoglitore: script non presente in /tmp"
echo "=== ferma per addestramento: fine $(date -u)"
