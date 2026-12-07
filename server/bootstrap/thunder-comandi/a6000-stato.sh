#!/usr/bin/env bash
# Sola lettura: schede, posti di llama occupati e lavori in corso sulla A6000.
{ echo "=== stato a6000 $(date -u)"
  nvidia-smi --query-gpu=index,name,memory.used,memory.total,utilization.gpu --format=csv,noheader
  for p in 8086 8087; do echo "porta $p posti occupati: $(curl -s -m 5 127.0.0.1:$p/slots | python3 -c 'import json,sys; s=json.load(sys.stdin); print(sum(1 for x in s if x.get("is_processing")), "su", len(s))' 2>&1)"; done
  echo "lavori:"; ps -eo pid,etimes,args | grep -E "python3 ([r]ifai_enigmi|[e]nigmi_v2|[p]rova_note)" | awk '{$1=$1; print}' | cut -c1-160
  echo "MIRA_URL per lavoro:"; for p in $(pgrep -f "python3 ([r]ifai_enigmi|[e]nigmi_v2)"); do tr '\0' '\n' < /proc/$p/environ | grep ^MIRA_URL= | sed "s/^/$p /"; done
  for f in /workspace/lavoro/rifai_nota_*.log; do echo "$f: rimandati $(grep -c "rimandato all'admin" $f), non riusciti $(grep -c "nessuna versione buona" $f), errori $(grep -c "  errore" $f)"; tail -n 2 $f | cut -c1-160; done
} >> /workspace/a6000.log 2>&1
