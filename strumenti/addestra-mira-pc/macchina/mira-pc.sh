#!/bin/bash
# Lato macchina del programma «Addestra Mira» (PC di Andrei, 13/12/2026).
# Il programma lo copia in /workspace/r/pc/ e lo lancia via SSH. Comandi e percorsi sono quelli della guida
# /mnt/project-files/mira-guida (prepara_thunder.sh, addestra.sh, converti.sh), provati il 13/12 sulla A100.
#
# Uso: mira-pc.sh prepara | addestra GIRI PARTENZA | esame ADATTATORE | salva NOME | stato | ferma
# Avanzamento per il programma: /workspace/r/pc/progresso.json
# Il token di Hugging Face lo scrive il programma in ~/.cache/huggingface/token (mai sulla riga di comando).
set -uo pipefail
R=/workspace/r; P=$R/pc; PY=$R/venv/bin/python; H=$R/venv/bin/hf
L=$R/llama.cpp; BIN=$L/build/bin
HFREPO=Kokkob/surrexi-macchine
mkdir -p $P/log $R/dati $R/adattatori 2>/dev/null || true
export HF_TOKEN=$(cat ~/.cache/huggingface/token 2>/dev/null)
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True

# ---------- avanzamento ----------
INIZIO=$(date +%s); FASI=1; FASE_N=0; FASE=""; LAVORO=""
fase() { FASE_N=$1; FASE=$2; scrivi "${3:-}" "${4:-0}"; }
scrivi() {   # scrivi DETTAGLIO PERCENTUALE_DELLA_FASE
  local perc
  perc=$(awk -v n="$FASE_N" -v f="$FASI" -v p="${2:-0}" 'BEGIN{printf "%.1f", ((n-1)+p/100)/f*100}')
  printf '{"attivo":true,"lavoro":"%s","fase":"%s","fase_n":%d,"fasi":%d,"dettaglio":"%s","percentuale":%s,"inizio":%d,"quando":%d}\n' \
    "$LAVORO" "$FASE" "$FASE_N" "$FASI" "${1//\"/}" "$perc" "$INIZIO" "$(date +%s)" > $P/progresso.tmp && mv $P/progresso.tmp $P/progresso.json
}
fine() {   # fine ESITO MESSAGGIO
  printf '{"attivo":false,"lavoro":"%s","esito":"%s","messaggio":"%s","fase":"%s","fase_n":%d,"fasi":%d,"percentuale":100,"inizio":%d,"quando":%d}\n' \
    "$LAVORO" "$1" "${2//\"/}" "$FASE" "$FASE_N" "$FASI" "$INIZIO" "$(date +%s)" > $P/progresso.tmp && mv $P/progresso.tmp $P/progresso.json
  echo "== $(date -u +%H:%M:%S) $LAVORO: $1 - $2"
  exit 0
}
guasto() { fine errore "$1"; }

# ---------- llama-server di prova (porta 8099) ----------
gguf_mira() { ls /workspace/gguf/Qwen4-35B-A3B-Q4_K_M-00001-of-00003.gguf 2>/dev/null; }
libs() { echo "$BIN:$(find $R/venv -path '*nvidia/*/lib' -type d 2>/dev/null | tr '\n' ':')"; }
llama_spegni() { pkill -f "llama-server.*--port 8099" 2>/dev/null; sleep 4; }
llama_accendi() {   # llama_accendi FILE_LORA_O_VUOTO PARALLELI CONTESTO
  llama_spegni
  local extra=(); [ -n "$1" ] && extra=(--lora "$1")
  LD_LIBRARY_PATH=$(libs) nohup setsid $BIN/llama-server -m "$(gguf_mira)" "${extra[@]}" --host 127.0.0.1 --port 8099 \
    -c "$3" --parallel "$2" -ngl 99 -t 6 --jinja > $P/log/llama.log 2>&1 < /dev/null &
  for _ in $(seq 1 120); do curl -fs -m 3 127.0.0.1:8099/health >/dev/null && return 0; sleep 5; done
  tail -20 $P/log/llama.log; return 1
}

# ---------- adattatore di partenza ----------
# PARTENZA: «nuovo» | «giro1» (il migliore verificato del 13/12) | «ultimo» (l'ultimo promosso dal programma)
cartella_partenza() {
  case "$1" in
    nuovo) echo "" ;;
    giro1) echo "$R/adattatori/giro1/adattatore" ;;
    ultimo) cat $R/adattatori/ultimo-promosso 2>/dev/null || echo "$R/adattatori/giro1/adattatore" ;;
    *) echo "$1" ;;
  esac
}
righe() { local n; n=$(grep -c . "$1" 2>/dev/null); echo "${n:-0}"; }
gguf_di() { ls "$1"/*.gguf "$(dirname "$1")"/*.gguf 2>/dev/null | head -1; }

# ---------- comandi ----------
prepara() {
  LAVORO=prepara; FASI=6
  [ -n "$HF_TOKEN" ] || guasto "manca il token di Hugging Face"
  fase 1 "Programmi di base" "pacchetti di sistema"
  sudo mkdir -p /workspace && sudo chown -R "$(id -un)" /workspace
  sudo apt-get update -q >/dev/null && sudo apt-get install -y -q git python3-venv jq >/dev/null || guasto "installazione dei pacchetti non riuscita"
  fase 2 "Python e librerie di addestramento" "torch, transformers 5.26.0, peft 0.22.0"
  if [ ! -x $PY ]; then python3 -m venv $R/venv || guasto "venv non creato"; fi
  $R/venv/bin/pip install -q torch "transformers==5.26.0" "peft==0.22.0" accelerate safetensors sentencepiece tiktoken gguf \
    "huggingface_hub[hf_xet]" numpy kernels nvidia-cuda-runtime-cu12 nvidia-cublas-cu12 >$P/log/pip.log 2>&1 || guasto "librerie Python non installate (log/pip.log)"
  $PY -c "import torch;assert torch.cuda.is_available()" || guasto "la scheda video non si vede da Python"
  fase 3 "Codice e adattatori dal tuo archivio" "Hugging Face $HFREPO"
  mkdir -p $R/codice
  cp -n $P/codice/* $R/codice/ 2>/dev/null   # copia del programma; quella del backup (se c'è) la sostituisce
  B=mira-addestramento/rammendo-20261213
  $H download $HFREPO --repo-type dataset --include "$B/giro1/**" "$B/finale/codice/**" --local-dir /workspace/backup >$P/log/hf.log 2>&1 \
    || guasto "download dal tuo archivio Hugging Face non riuscito (token?)"
  [ -d /workspace/backup/$B/finale/codice ] && cp -r /workspace/backup/$B/finale/codice/* $R/codice/
  mkdir -p $R/adattatori/giro1 && cp -r /workspace/backup/$B/giro1/adattatore /workspace/backup/$B/giro1/mira-lora.gguf $R/adattatori/giro1/
  fase 4 "llama.cpp (per far parlare Mira)" "versione 1579b02"
  if [ ! -f $L/convert_lora_to_gguf.py ]; then
    git init -q $L && git -C $L fetch -q --depth 1 https://github.com/ggml-org/llama.cpp.git 1579b02545274244eb159d204218d8dfab37baf0 \
      && git -C $L checkout -q FETCH_HEAD || guasto "sorgente llama.cpp non scaricato"
  fi
  $H download $HFREPO --repo-type dataset --include "macchine/thunder-5qbvdn14/surrexi2-qwen4/llama-1579b02545274244eb159d204218d8dfab37baf0-cuda-sm80/**" \
    --local-dir /workspace/dl >>$P/log/hf.log 2>&1 || guasto "llama-server non scaricato"
  mkdir -p $BIN && find /workspace/dl -path "*cuda-sm80*" -type f -exec cp -L {} $BIN/ \; && chmod +x $BIN/llama-server
  fase 5 "Modello FP8 per addestrare (60 GB)" "può volerci 10-20 minuti"
  ( while sleep 20; do scrivi "$(du -sh /workspace/fp8 2>/dev/null | cut -f1) scaricati su ~60 GB" \
      "$(du -sBG /workspace/fp8 2>/dev/null | tr -dc 0-9 | awk '{v=$1/60*100; if(v>99)v=99; print int(v)}')"; done ) & SPIA=$!
  $H download Qwen/Qwen4-35B-A3B-FP8 --local-dir /workspace/fp8 --max-workers 16 >>$P/log/hf.log 2>&1; ok=$?
  kill $SPIA 2>/dev/null; [ $ok = 0 ] || guasto "modello FP8 non scaricato"
  fase 6 "Modello GGUF per far parlare Mira (21 GB)" ""
  $H download ggml-org/Qwen4-35B-A3B-GGUF --include "Qwen4-35B-A3B-Q4_K_M-*" --local-dir /workspace/gguf --max-workers 8 >>$P/log/hf.log 2>&1 \
    || guasto "modello GGUF non scaricato"
  touch $R/PRONTO
  fine ok "Macchina pronta: $(df -h /workspace | tail -1 | awk '{print $4}') liberi sul disco"
}

# Domande dell'esame a Mira con adattatore spento (scala 0) e/o acceso (scala 1). Risposte in $2/risposte-S.jsonl
esame_su() {   # esame_su FILE_GGUF_O_VUOTO CARTELLA SCALE
  local lora=$1 usc=$2 scale=$3
  mkdir -p "$usc"
  [ -s $R/dati/esame.jsonl ] || return 0
  llama_accendi "$lora" 4 131072 || guasto "Mira non parte (log/llama.log)"
  for s in ${scale//,/ }; do
    [ -z "$lora" ] && [ "$s" = 1 ] && continue
    [ -n "$lora" ] && curl -s -m 30 127.0.0.1:8099/lora-adapters -H 'content-type: application/json' -d "[{\"id\":0,\"scale\":$s}]" >/dev/null
    $PY $P/codice/esame_mira.py $R/dati/esame.jsonl "$usc/risposte-$s.jsonl" "$P/esame-avanza.txt" &
    local pid=$!
    while kill -0 $pid 2>/dev/null; do
      { read -r fatte tot < $P/esame-avanza.txt; } 2>/dev/null || { fatte=0; tot=1; }
      scrivi "adattatore $([ "$s" = 0 ] && echo spento || echo acceso): $fatte domande su $tot" "$(( fatte * 100 / (tot>0?tot:1) ))"
      sleep 10
    done
    wait $pid || guasto "esame non riuscito"
  done
}

addestra() {   # addestra GIRI PARTENZA [NOME]
  LAVORO=addestra; local giri=${1:-1} part; part=$(cartella_partenza "${2:-giro1}")
  [ -f $R/PRONTO ] || guasto "la macchina non è ancora pronta: prima «Prepara»"
  [ -s $R/dati/dati.jsonl ] || guasto "nessun file approvato da addestrare"
  local G=$R/giri/${3:-$(date -u +%Y%m%d-%H%M)}; mkdir -p $G
  FASI=$(( 4 + giri ))
  echo "$G" > $P/giro-in-corso
  local lora_prima=""; [ -n "$part" ] && lora_prima=$(gguf_di "$part")
  fase 1 "Esame prima dell'addestramento" "Mira com'è adesso"
  esame_su "$lora_prima" $G/esame-prima "$([ -n "$lora_prima" ] && echo 1 || echo 0)"
  fase 2 "Ragionamento sugli esempi che non ce l'hanno" "Mira di base"
  local senza; senza=$($PY -c "import json,sys;print(sum(1 for r in open(sys.argv[1]) if r.strip() and not json.loads(r)['messages'][-1].get('reasoning_content')))" $R/dati/dati.jsonl)
  if [ "$senza" -gt 0 ]; then
    llama_accendi "" 8 131072 || guasto "Mira di base non parte (log/llama.log)"
    LLAMA=http://127.0.0.1:8099 PARALLELI=8 SCARTI=$G/scarti.jsonl $PY $R/codice/aggiungi_pensiero.py $R/dati/dati.jsonl $G/dati-con-pensiero.jsonl >$G/pensiero.log 2>&1 &
    local pid=$!; local tot; tot=$(righe $R/dati/dati.jsonl)
    while kill -0 $pid 2>/dev/null; do
      local fatte; fatte=$(( $(righe $G/dati-con-pensiero.jsonl) + $(righe $G/scarti.jsonl) ))
      scrivi "$fatte esempi su $tot" "$(( fatte * 100 / (tot>0?tot:1) ))"; sleep 15
    done
    wait $pid || guasto "aggiunta del ragionamento non riuscita ($G/pensiero.log)"
  else
    cp $R/dati/dati.jsonl $G/dati-con-pensiero.jsonl
  fi
  [ -s $G/dati-con-pensiero.jsonl ] || guasto "nessun esempio rimasto dopo il controllo del ragionamento"
  llama_spegni   # la scheda serve tutta all'addestramento
  local n; n=$(righe $G/dati-con-pensiero.jsonl)
  local prec="$part"
  for g in $(seq 1 "$giri"); do
    fase $(( 2 + g )) "Addestramento, giro $g di $giri" "$n esempi"
    : > $G/passi-$g.jsonl
    DATI=$G/dati-con-pensiero.jsonl PARTENZA="$prec" USCITA=$G/adattatore-$g MODELLO=/workspace/fp8 MAX_TOKEN=4096 LOTTO_TOKEN=2048 \
      ACCUMULO=4 RANGO=16 LR=5e-5 REGISTRO_PASSI=$G/passi-$g.jsonl SEME=$(( 7 + g )) \
      $PY $R/codice/addestra_mira.py > $G/addestra-$g.log 2>&1 &
    local pid=$!
    while kill -0 $pid 2>/dev/null; do
      local u; u=$(tail -1 $G/passi-$g.jsonl 2>/dev/null)
      local visti; visti=$(echo "$u" | sed -n 's/.*"esempi": *\([0-9]*\).*/\1/p'); visti=${visti:-0}
      scrivi "$visti esempi su $n · perdita $(echo "$u" | sed -n 's/.*"perdita": *\([0-9.]*\).*/\1/p')" "$(( visti * 100 / (n>0?n:1) ))"
      sleep 15
    done
    wait $pid; [ -f $G/adattatore-$g/adapter_model.safetensors ] || guasto "addestramento giro $g non riuscito ($G/addestra-$g.log)"
    prec=$G/adattatore-$g
  done
  fase $(( 3 + giri )) "Conversione per Mira (GGUF)" "circa 5 minuti"
  CUDA_VISIBLE_DEVICES="" PYTHONPATH=$L/gguf-py $PY $L/convert_lora_to_gguf.py "$prec" --base /workspace/fp8 --outfile /tmp/separato.gguf --outtype f16 >$G/converti.log 2>&1 \
    && PYTHONPATH=$L/gguf-py $PY $R/codice/unisci_qkv_gate_lora.py /tmp/separato.gguf "$prec/mira-lora.gguf" >>$G/converti.log 2>&1 && rm -f /tmp/separato.gguf \
    || guasto "conversione non riuscita ($G/converti.log)"
  sha256sum "$prec/mira-lora.gguf" > "$prec/mira-lora.sha256"
  echo "$prec" > $G/adattatore-finale
  fase $(( 4 + giri )) "Esame dopo l'addestramento" "stesse domande, adattatore nuovo"
  esame_su "$prec/mira-lora.gguf" $G/esame-dopo 1
  llama_spegni
  fine ok "Addestramento finito: $giri giri su $n esempi"
}

esame() {   # esame ADATTATORE (nuovo=senza | giro1 | ultimo | cartella) [NOME]
  LAVORO=esame; FASI=1
  [ -f $R/PRONTO ] || guasto "la macchina non è ancora pronta: prima «Prepara»"
  local part; part=$(cartella_partenza "${1:-ultimo}")
  local lora=""; [ -n "$part" ] && lora=$(gguf_di "$part")
  local E=$R/esami/${2:-$(date -u +%Y%m%d-%H%M)}; echo "$E" > $P/esame-in-corso
  fase 1 "Solo esame" "nessun addestramento, adattatore non toccato"
  esame_su "$lora" $E "$([ -n "$lora" ] && echo 0,1 || echo 0)"
  llama_spegni
  fine ok "Esame finito"
}

promuovi() { echo "$1" > $R/adattatori/ultimo-promosso; echo ok; }

salva() {   # salva NOME: giri, esami, dati e registri su HF, poi verifica riletta file per file
  LAVORO=salva; FASI=2
  local dest="mira-addestramento/pc-andrei/${1:-$(date -u +%Y%m%d-%H%M)}"
  fase 1 "Caricamento su Hugging Face" "$HFREPO/$dest"
  $PY $P/codice/salva_verifica.py $R "$dest" $P/salva-esito.json > $P/log/salva.log 2>&1 &
  local pid=$!
  while kill -0 $pid 2>/dev/null; do scrivi "$(tail -1 $P/log/salva.log 2>/dev/null | cut -c1-120)" 50; sleep 10; done
  wait $pid
  fase 2 "Verifica" "riletto file per file"
  grep -q '"verificato": true' $P/salva-esito.json 2>/dev/null && fine ok "BACKUP VERIFICATO in $dest" || fine errore "backup NON verificato: non spegnere ($(tail -2 $P/log/salva.log | tr '\n' ' '))"
}

stato() {
  echo "{\"progresso\":$(cat $P/progresso.json 2>/dev/null || echo null),"
  echo "\"pronto\":$([ -f $R/PRONTO ] && echo true || echo false),"
  echo "\"giro\":\"$(cat $P/giro-in-corso 2>/dev/null)\",\"esame\":\"$(cat $P/esame-in-corso 2>/dev/null)\","
  echo "\"ultimo_promosso\":\"$(cat $R/adattatori/ultimo-promosso 2>/dev/null)\","
  echo "\"gpu\":\"$(nvidia-smi --query-gpu=utilization.gpu,memory.used,memory.total --format=csv,noheader 2>/dev/null | head -1)\","
  echo "\"disco\":\"$(df -h /workspace 2>/dev/null | tail -1 | awk '{print $4" liberi su "$2}')\"}"
}

ferma() { pkill -f "mira-pc.sh (addestra|esame|prepara|salva)"; pkill -f addestra_mira.py; pkill -f aggiungi_pensiero.py; pkill -f esame_mira.py; llama_spegni
  LAVORO=fermato; fine fermato "Fermato da te"; }

case "${1:-}" in
  prepara) prepara ;;
  addestra) addestra "${2:-1}" "${3:-giro1}" "${4:-}" ;;
  esame) esame "${2:-ultimo}" "${3:-}" ;;
  salva) salva "${2:-}" ;;
  promuovi) promuovi "$2" ;;
  stato) stato ;;
  ferma) ferma ;;
  *) echo "uso: $0 prepara|addestra GIRI PARTENZA|esame ADATTATORE|salva NOME|stato|ferma"; exit 2 ;;
esac
