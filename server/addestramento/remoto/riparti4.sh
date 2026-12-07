#!/bin/bash
# Prova con registro completo (i passi non comparivano nel filtro) e scelta della lunghezza massima che entra,
# dalla più lunga in giù; poi ciclo continuo. Il ciclo rifà i giri falliti con gli stessi dati.
set -u
D=/workspace/mira-addestramento; C=$D/codice; PY=$D/venv/bin/python
pkill -f "riparti.sh|riparti2.sh|riparti3.sh|remoto/ciclo.sh|prova_misurata.sh"; pkill -f "addestra_mira.py|valuta_mira.py|prepara_dataset.py"; sleep 8
export MODELLO=/workspace/cache-huggingface/qwen4-35b-a3b-fp8 PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
if nvidia-smi --query-gpu=name --format=csv,noheader | grep -q A100; then
  M=a100; L="8192 4096 2048"; DS="musr oasst2 aya simplestories"
else
  M=a6000; L="4096 2048"; DS="altered mintaka coedit smoltalk"
fi
cd /workspace/allusive 2>/dev/null || cd $D
MT=""
for x in $L; do
  echo "== $(date -u +%T) prova $M MAX_TOKEN=$x"
  # esempi LUNGHI quasi quanto x token (turni di chat veri messi in fila), sennò la prova non misura nulla
  $PY - $x <<'PY'
import json, sys
x = int(sys.argv[1]); righe = [json.loads(r) for r in open("/workspace/mira-addestramento/prova/chat.jsonl") if r.strip()]
fuori = open(f"/workspace/mira-addestramento/prova/lungo-{x}.jsonl", "w"); i = 0
for _ in range(6):
    msg = []
    while sum(len(m["content"]) for m in msg) < 2.6 * x and i < len(righe):
        msg += [m for m in righe[i]["messages"] if m["role"] in ("user", "assistant")]; i += 1
    while msg and msg[-1]["role"] != "assistant": msg.pop()
    fuori.write(json.dumps({"messages": msg}, ensure_ascii=False) + "\n")
PY
  DATI=$D/prova/lungo-$x.jsonl MAX_TOKEN=$((x + x / 2)) PROVA=4 ACCUMULO=1 timeout 1500 $PY $C/addestra_mira.py REGISTRO_PASSI=$D/prova/passi-$M-$x.jsonl > $D/prova/grezzo-$M-$x.log 2>&1
  grep -E "caricato|Error|out of memory" $D/prova/grezzo-$M-$x.log | tail -3; cat $D/prova/passi-$M-$x.jsonl 2>/dev/null
  if grep -q "\"passo\": 4" $D/prova/passi-$M-$x.jsonl 2>/dev/null; then MT=$x; break; fi
done
MT=${MT:-2048}
echo "== $(date -u +%T) ciclo $M con MAX_TOKEN=$MT"
MACCHINA=$M MAX_TOKEN=$MT DATASET_MACCHINA="$DS" bash $C/remoto/ciclo.sh
