#!/usr/bin/env bash
# Sola lettura: copia in fondo al registro della A6000 i tentativi della prova note.
{ echo "=== leggi prova $(date -u)"; pgrep -af prova_note.py | grep -v pgrep
  python3 -c "
import json
for r in json.load(open('/workspace/prova_note/prova_note.json')):
    print('##', r['parola'], r['indizio'], '->', r.get('metodo_nuovo'))
    for t in r['tentativi_nuovo']: print('  T', t['segue'], '|', t['dopo'], '|', t['perche'][:160])
"; tail -n 30 /workspace/lavoro/rifai_prova_note.log; } >> /workspace/a6000.log 2>&1
