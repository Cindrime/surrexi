#!/bin/bash
D=/workspace/mira-addestramento
md5sum $D/codice/addestra_mira.py; sed -n 112,122p $D/codice/addestra_mira.py
grep -c . $D/prova/grezzo-a100-8192.log; grep -n "passo\|PROVA" $D/prova/grezzo-*.log | cut -c1-300
$D/venv/bin/python -c "
import json
for r in open('$D/prova/lungo-8192.jsonl'): m=json.loads(r)['messages']; print(len(m), sum(len(x['content']) for x in m), m[-1]['role'])
" 2>&1 | head
tail -3 $D/giri/*/addestra.log | cut -c1-300
