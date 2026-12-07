#!/bin/bash
# Sola lettura: perché il backup di Mira su Hugging Face non si aggiorna.
echo "--- archivio.log (ultime righe)"; tail -40 /workspace/archivio.log 2>/dev/null | cut -c1-300
echo "--- processo"; ps -eo pid,etime,stat,args | grep -E "[a]rchivio-agent" | cut -c1-200
echo "--- stato locale"; python3 -c "import json;d=json.load(open('/workspace/.surrexi-volume.json'));print({k:v for k,v in d.items() if 'token' not in k.lower()})" 2>&1 | cut -c1-400
ls -la --time-style=+%F_%T /workspace/esempi-enigmi.jsonl /workspace/allusive/lavoro/caso_v7_en.json 2>/dev/null
ls -t /workspace/allusive/lavoro | head -5
