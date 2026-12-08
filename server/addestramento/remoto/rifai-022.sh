#!/bin/bash
# Giro a100-022 fallito 3 volte per disco pieno al salvataggio (dati intatti). Libera SOLO cache rigenerabile
# (pip) e rifà quel giro (addestramento + valutazione) come ciclo.sh, senza aprirne di nuovi.
set -u
cd /workspace/allusive   # lo spegnimento automatico conta il lavoro con cwd qui
export MODELLO=/workspace/cache-huggingface/qwen4-35b-a3b-fp8 PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
D=/workspace/mira-addestramento; C=$D/codice; PY=$D/venv/bin/python; G=$D/giri/a100-022
df -h /workspace | tail -1
echo $(( $(cat $G/tentativi) + 1 )) > $G/tentativi; rm -rf $G/adattatore
P=$(grep -l '"promosso": true' $D/giri/a100-*/valutazione.json | tail -1 | xargs dirname); echo "parto da $P $(date -u +%T)"
mv $G/passi.jsonl $G/passi-fallito-$(date +%H%M).jsonl 2>/dev/null
MACCHINA=a100 MAX_TOKEN=4096 LOTTO_TOKEN=4096 ACCUMULO=2 REGISTRO_PASSI=$G/passi.jsonl DATI=$G/addestra.jsonl USCITA=$G/adattatore PARTENZA=$P/adattatore $PY $C/addestra_mira.py > $G/addestra.log 2>&1 || { echo "FALLITO di nuovo"; tail -3 $G/addestra.log; exit 1; }
ADATTATORE=$G/adattatore COMPITO=$G/prova.jsonl CONTROLLO=$D/controllo/chat.jsonl $PY $C/valuta_mira.py > $G/valuta.log 2>&1
cp $G/adattatore/valutazione.json $G/ 2>/dev/null; echo "$(date -u +%T) giro 22: $(tail -1 $G/valuta.log)"; sync; df -h /workspace | tail -1
