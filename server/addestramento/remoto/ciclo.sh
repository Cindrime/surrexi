#!/bin/bash
# Ciclo continuo di addestramento su QUESTA macchina, finché esiste il file STOP.
# Ogni giro: materiale nuovo → controllo qualità → 5% da parte per la prova → addestramento (riparte dall'ultimo
# adattatore promosso) → valutazione prima/dopo → salvataggio in giri/ (TUTTI i giri restano, anche i bocciati).
# Variabili: MACCHINA (a100|a6000), LOTTO, MAX_TOKEN, DATASET_MACCHINA
#   A100 (esempi lunghi): DATASET_MACCHINA="musr oasst2 aya simplestories" MAX_TOKEN=8192
#   A6000 (correzioni e brevi): DATASET_MACCHINA="altered mintaka coedit smoltalk" MAX_TOKEN=2048 (+ esempi Allusive)
set -u
D=/workspace/mira-addestramento; C=$D/codice; PY=$D/venv/bin/python
M=${MACCHINA:-a100}; LOTTO=${LOTTO:-2000}
export MODELLO=/workspace/cache-huggingface/qwen4-35b-a3b-fp8 PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True HF_HUB_ENABLE_HF_TRANSFER=1
mkdir -p $D/giri $D/dati $D/controllo
cd /workspace/allusive 2>/dev/null || cd $D     # cwd in /workspace/allusive = la macchina risulta «al lavoro»
k=$(ls -d $D/giri/$M-* 2>/dev/null | wc -l)
while [ ! -f $D/STOP ]; do
  # un giro fallito (niente adattatore) si RIFÀ con gli stessi dati: nessun materiale perso né saltato (max 3 tentativi)
  G=""
  for g in $(ls -d $D/giri/$M-* 2>/dev/null); do
    [ -f $g/adattatore/adapter_config.json ] || [ -f $g/abbandonato ] || [ -f $g/poco ] || [ ! -s $g/addestra.jsonl ] && continue
    G=$g; break
  done
  if [ -n "$G" ]; then
    t=$(( $(cat $G/tentativi 2>/dev/null || echo 0) + 1 )); echo $t > $G/tentativi
    if (( t > 3 )); then touch $G/abbandonato; echo "giro $G fallito 3 volte: messo da parte (dati restano lì)"; continue; fi
    echo "== $(date -u +%F' '%T) RIFACCIO $G (tentativo $t)"
  else
  k=$((k+1)); G=$D/giri/$M-$(printf %03d $k); mkdir -p $G
  echo "== $(date -u +%F' '%T) giro $k su $M"
  # 1) materiale nuovo (licenze ammesse, filtri di qualità, niente doppioni fra i giri)
  rm -f $D/dati/*.jsonl
  for ds in ${DATASET_MACCHINA:-musr oasst2 aya simplestories}; do
    $PY $C/prepara_dataset.py --dataset $ds --lotto $LOTTO --uscita $D/dati >> $G/dati.log 2>&1 || echo "dataset $ds: errore" >> $G/dati.log
  done
  ls /workspace/allusive/lavoro/esempi_addestramento/*.jsonl /workspace/esempi-enigmi.jsonl /workspace/lavoro/esempi*.jsonl 2>/dev/null \
    | xargs -r $PY $C/converti_esempi.py $D/dati/allusive-esempi.jsonl >> $G/dati.log 2>&1
  cat $D/dati/*.jsonl > $G/lotto.jsonl 2>/dev/null
  $PY $C/dividi_prova.py $G/lotto.jsonl $G/addestra.jsonl $G/prova.jsonl >> $G/dati.log
  [ -s $D/controllo/chat.jsonl ] || head -n 80 $G/prova.jsonl > $D/controllo/chat.jsonl   # set fisso del primo giro
  if [ $(wc -l < $G/addestra.jsonl) -lt 50 ]; then touch $G/poco; echo "materiale finito o troppo poco: attendo 30 min"; sleep 1800; continue; fi
  fi
  # 2) addestramento, ripartendo dall'ultimo adattatore promosso
  P=$(grep -l '"promosso": true' $D/giri/$M-*/valutazione.json 2>/dev/null | tail -1 | xargs -r dirname)
  REGISTRO_PASSI=$G/passi.jsonl DATI=$G/addestra.jsonl USCITA=$G/adattatore PARTENZA=${P:+$P/adattatore} $PY $C/addestra_mira.py > $G/addestra.log 2>&1 || { echo "addestramento fallito, vedi $G/addestra.log"; sleep 60; continue; }
  # 3) valutazione prima/dopo
  ADATTATORE=$G/adattatore COMPITO=$G/prova.jsonl CONTROLLO=$D/controllo/chat.jsonl $PY $C/valuta_mira.py > $G/valuta.log 2>&1
  cp $G/adattatore/valutazione.json $G/ 2>/dev/null
  echo "$(date -u +%T) giro $k: $(tail -1 $G/valuta.log)"
  sync
done
echo "STOP trovato: ciclo finito $(date -u)"
