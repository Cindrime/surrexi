#!/bin/bash
echo "sleep: $(pgrep -x sleep | wc -l)"
pgrep -x sleep | head -400 | xargs -r ps -o ppid= -p | sort | uniq -c | sort -rn | head -5 | while read n pp; do echo "$n figli di $pp: $(ps -o pid,stat,etime,args -p $pp | tail -1 | cut -c1-200)"; echo "  nonno: $(ps -o pid,stat,args -p $(ps -o ppid= -p $pp) | tail -1 | cut -c1-200)"; done
for p in $(pgrep -f "remoto/ciclo.sh"); do tr '\0' '\n' < /proc/$p/environ | grep -E "^MAX_T" | sed 's/TOKEN/TK/'; done
uptime
