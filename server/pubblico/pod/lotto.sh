#!/bin/bash
# Addestramento a lotto di Surrexi (1/12/2026): dati verificati + coda del pod.
# Fa tutto da solo e scrive l'andamento in /workspace/lotto_stato.txt
B=/workspace/aehtra; D=$B/lotto; S=${AFFINITY_URL:-https://aehtra.giveme1m.it}; ST=/workspace/lotto_stato.txt
UA="Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0"
# Due adattatori (2/12/2026): BERSAGLIO=aethra (chat, predefinito) o BERSAGLIO=affinity (enigmi del gioco).
# Ognuno ha i suoi file (quelli caricati come «Regista di AFFINITY» vanno solo ad affinity), la sua
# cartella di lavoro, il suo esame e il suo adattatore; la chat non viene mai toccata da un lotto affinity.
BERSAGLIO=${BERSAGLIO:-aethra}
# 3/12/2026: «Fai solo l'esame» dall'app: il cervello da esaminare (aethra o affinity) lo dice il server
if [ "$SOLO_ESAME" = "1" ]; then
  SCELTO=$(curl -s -m 15 -A "$UA" "$S/api/aehtra/esame-bersaglio?k=$(python3 -c 'import os,urllib.parse;print(urllib.parse.quote(os.environ.get("AFFINITY_TOKEN","")))')" 2>/dev/null)
  [ "$SCELTO" = "affinity" ] && BERSAGLIO=affinity  # i pod vecchi passano sempre aethra: vale la scelta dell'app
fi
export BERSAGLIO
[ "$BERSAGLIO" = "affinity" ] && D=$B/lotto_affinity
ETI=""; [ "$BERSAGLIO" = "affinity" ] && ETI="[AFFINITY] "
mkdir -p $D; cd $B/script
# la chiave del server si prende da Surrexi già accesa, così anche il primo messaggio arriva al server
TP=$(pgrep -f 'uvicorn aehtra_server:app' | head -1); [ -n "$TP" ] && export $(tr '\0' '\n' < /proc/$TP/environ | grep -E '^AFFINITY_TOKEN=' | head -1)
# l'andamento va anche sul server: il disco del pod si cancella se il pod si ferma (1/12/2026)
dico() { set -- "$ETI$*"; echo "$(date +%H:%M:%S) $*" >> $ST; curl -s -m 15 --retry 3 --retry-all-errors -A "$UA" -X POST "$S/api/aehtra/lotto-stato?k=$(python3 -c 'import os,urllib.parse;print(urllib.parse.quote(os.environ.get("AFFINITY_TOKEN","")))')" -H 'content-type: application/json' -d "$(python3 -c 'import json,sys;print(json.dumps({"riga":sys.argv[1]}))' "$(date +%H:%M:%S) $*")" > /dev/null 2>&1 || true; }
# avanzamento in percentuale per il pannello dell'app (progresso.py, ogni 20 secondi)
TOKQ() { python3 -c 'import os,urllib.parse;print(urllib.parse.quote(os.environ.get("AFFINITY_TOKEN","")))'; }
manda_prog() { curl -s -m 15 -A "$UA" -X POST "$S/api/aehtra/lotto-progresso?k=$(TOKQ)" -H 'content-type: application/json' -d "$1" > /dev/null; }
fase() { # fase <nome>: segna l'inizio e quanto è durata la precedente
  python3 - "$D" "$1" <<'PY'
import json,sys,time,os
d,nome=sys.argv[1],sys.argv[2]; t=json.load(open(d+"/tempi.json")) if os.path.exists(d+"/tempi.json") else {}
try:
    vecchia=open(d+"/fase").read().split()
    if vecchia: t["durata_"+vecchia[0]]=time.time()-float(vecchia[1])
except OSError: pass
json.dump(t,open(d+"/tempi.json","w"))
PY
  echo "$1 $(date +%s) $(stat -c %s $D/log.txt 2>/dev/null || echo 0)" > $D/fase; }
# PEZZO=aethra_01 -> impara solo quel file (+ 100 esempi dei pezzi già fatti, per non dimenticarli)
if [ -n "$PEZZO" ]; then dico "inizio pezzo $PEZZO"; else : > $ST; dico "inizio"; fi
rm -f $D/tempi.json $D/valuta_prog; fase preparazione
( while [ -f $D/fase ]; do J=$(PEZZO=$PEZZO python3 $B/script/progresso.py $D 2>/dev/null); [ -n "$J" ] && [ -f $D/fase ] && manda_prog "$J"; sleep 20; done ) &
PROG=$!
fine_prog() { rm -f $D/fase; kill $PROG 2>/dev/null; manda_prog "{\"attivo\":false,\"percentuale\":100,\"fase\":\"$1\",\"pezzo\":\"$PEZZO\"}"; }
# voce (2/12/2026): se lotto.sh l'ha messa in pausa, si riaccende comunque alla fine, anche dopo un errore
VOCE_PAUSA=0
riaccendi_voce() { [ "$VOCE_PAUSA" = "1" ] || return 0; VOCE_PAUSA=0; ( cd $B/script && nohup bash voce_avvia.sh >> $B/voce.log 2>&1 & ); dico "voce riaccesa"; }
trap 'riaccendi_voce; [ -f $D/fase ] && fine_prog "Fermato (errore o interruzione)"' EXIT
for f in aehtra_addestra.py aehtra_valuta.py aehtra_server.py progresso.py aehtra_dividi.py voce_avvia.sh; do curl -fsSL "$S/pod/$f" -o "$f.nuovo" && mv "$f.nuovo" "$f"; done
# I dati non stanno più nella repo pubblica: si caricano a mano in /workspace/dati_privati (*.jsonl; prova.jsonl = prova esclusa)
PRIV=/workspace/dati_privati
mkdir -p $PRIV; [ "$PEZZO" = "caricati" ] || [ "$PEZZO" = "esame" ] || ls $PRIV/*.jsonl > /dev/null 2>&1 || { dico "ERRORE: nessun dato in $PRIV"; exit 1; }
# esame di riserva (2/12/2026): dai file del pod si prendono solo le domande del proprio cervello
# (prova.jsonl = indovinare la parola, va ad AFFINITY; prova_quotidiano.jsonl = uso comune, va a Surrexi)
python3 aehtra_dividi.py $BERSAGLIO esame $D/prova.jsonl $PRIV/prova.jsonl $PRIV/prova_quotidiano.jsonl > /dev/null 2>&1 || : > $D/prova.jsonl
# esame caricato dall'app (file segnati «esame»): se c'è, è quello che vale
python3 - "$S" "$D" <<'PY' && dico "esame preso dal server: $(wc -l < $D/prova.jsonl) domande"
import json,os,sys,urllib.request,urllib.parse
s,d=sys.argv[1:3]; k=urllib.parse.quote(os.environ.get("AFFINITY_TOKEN","")); ua={"user-agent":"Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0"}
try: el=json.loads(urllib.request.urlopen(urllib.request.Request(f"{s}/api/aehtra/dati-elenco?k={k}",headers=ua),timeout=60).read())
except Exception: sys.exit(1)
aff=os.environ.get("BERSAGLIO")=="affinity"
ids=[f["id"] for f in el["file"] if f["stato"]=="esame" and (("affinity" in str(f.get("nome","")).lower())==aff)]
if not ids: sys.exit(1)
t="".join(urllib.request.urlopen(urllib.request.Request(f"{s}/api/aehtra/dati-scarica?k={k}&id={i}",headers=ua),timeout=120).read().decode() for i in ids)
open(d+"/prova.jsonl","w",encoding="utf-8").write(t)
PY
# anche l'esame caricato dall'app si filtra: dentro restano solo le domande del proprio cervello
[ -s $D/prova.jsonl ] && python3 aehtra_dividi.py $BERSAGLIO esame $D/prova_filtrata.jsonl $D/prova.jsonl > /dev/null 2>&1 && [ -s $D/prova_filtrata.jsonl ] && mv $D/prova_filtrata.jsonl $D/prova.jsonl
[ -s $D/prova.jsonl ] || { dico "ERRORE: manca l'esame (prova.jsonl): caricalo dall'app come «esame»"; exit 1; }
# SOLO_ESAME=1 (2/12/2026, tasto «Fai solo l'esame» nell'app): esame dell'adattatore attuale e basta
if [ "$SOLO_ESAME" = "1" ]; then
  fase esame_prima
  rm -f $D/esito_prima.json
  VALUTA_PROG=$D/valuta_prog python3 aehtra_valuta.py $D/prova.jsonl $D/esito_prima.json >> $D/log.txt 2>&1 || { dico "ERRORE: l'esame non è riuscito: $(tail -2 $D/log.txt | tr '\n' ' ' | cut -c1-200)"; fine_prog "Errore"; exit 1; }
  md5sum < $D/prova.jsonl | cut -c1-32 > $D/esito_prima.md5
  dico "prima: $(tail -1 $D/log.txt)"
  AREE=$(python3 -c "
import json
a=json.load(open('$D/esito_prima.json')).get('quotidiano_aree') or {}
print(', '.join(f'{k} {v[0]}->{v[0]}/{v[1]}' for k,v in a.items()))" 2>/dev/null); [ -n "$AREE" ] && dico "aree: $AREE"
  mkdir -p $D/esami; cp $D/esito_prima.json $D/esami/$(date +%m%d_%H%M)_solo_esame.json
  dico "SOLO ESAME"; fine_prog "Esame fatto"; dico "FINE pezzo esame"; exit 0
fi
# PEZZO=caricati: i file caricati dall'app e approvati dall'admin si scaricano dal server (1/12/2026)
if [ "$PEZZO" = "caricati" ]; then
  python3 - "$S" "$PRIV" "$D" <<'PY'
import json,os,sys,urllib.request,urllib.parse
s,priv,d=sys.argv[1:4]; k=urllib.parse.quote(os.environ.get("AFFINITY_TOKEN",""))
ua={"user-agent":"Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0"}
el=json.loads(urllib.request.urlopen(urllib.request.Request(f"{s}/api/aehtra/dati-elenco?k={k}",headers=ua),timeout=60).read())
aff=os.environ.get("BERSAGLIO")=="affinity"
ids=[f["id"] for f in el["file"] if f["stato"]=="approvato" and ((f.get("identita")=="affinity")==aff)]
if not ids:
    print("nessun file approvato per", os.environ.get("BERSAGLIO")); sys.exit(3)
# le domande dell'esame non si addestrano mai (l'esame deve misurare, non ripetere)
esame=set()
for r in open(d+"/prova.jsonl",encoding="utf-8"):
    if r.strip():
        m=[x for x in json.loads(r)["messages"] if x["role"]=="user"]
        if m: esame.add(m[-1]["content"].strip().lower())
righe,tolte=[],0
for i in ids:
    for r in urllib.request.urlopen(urllib.request.Request(f"{s}/api/aehtra/dati-scarica?k={k}&id={i}",headers=ua),timeout=120).read().decode().splitlines():
        if not r.strip(): continue
        u=[x for x in json.loads(r)["messages"] if x["role"]=="user"]
        if u and u[-1]["content"].strip().lower() in esame: tolte+=1; continue
        righe.append(r)
open(priv+"/caricati.jsonl","w",encoding="utf-8").write("\n".join(righe)+("\n" if righe else ""))
open(d+"/caricati_ids","w").write(" ".join(ids))
print(len(ids),"file,",len(righe),"esempi, tolti perché uguali all'esame:",tolte)
PY
  ESITO=$?
  [ $ESITO -eq 3 ] && { dico "nessun file approvato per questo adattatore: niente da fare"; fine_prog "Niente da fare"; exit 0; }
  [ $ESITO -eq 0 ] || { dico "ERRORE: non riesco a scaricare i file approvati"; fine_prog "Errore"; exit 1; }
  dico "file dall'app: $(cat $D/caricati_ids | wc -w) approvati, $(wc -l < $PRIV/caricati.jsonl) esempi"
fi
if [ -n "$PEZZO" ]; then
  [ -s $PRIV/$PEZZO.jsonl ] || { dico "ERRORE: manca $PRIV/$PEZZO.jsonl"; exit 1; }
  cp $PRIV/$PEZZO.jsonl $D/nuovi.jsonl
  # ripasso (2/12/2026): 100 esempi già imparati, ma solo del proprio cervello; per Surrexi con l'identità della chat
  python3 aehtra_dividi.py $BERSAGLIO ripasso $D/ripasso.jsonl 100 $B/lotto/fatti.jsonl $B/lotto_affinity/fatti.jsonl $(ls $PRIV/*.jsonl 2>/dev/null | grep -v '/prova' | grep -v '/caricati.jsonl$') > /dev/null 2>&1 || : > $D/ripasso.jsonl
else cat $(ls $PRIV/*.jsonl | grep -v '/prova.jsonl$' | grep -v '/prova_quotidiano.jsonl$' | grep -v '/caricati.jsonl$') > $D/nuovi.jsonl; : > $D/ripasso.jsonl; fi
grep -q "tok = getattr" aehtra_addestra.py || { dico "ERRORE: script vecchio"; exit 1; }
# la coda del pod si mette da parte, così il ciclo automatico non parte insieme
Q=$B/feedback/esempi_da_imparare.jsonl
[ "$BERSAGLIO" = "affinity" ] || { [ -s $Q ] && cat $Q >> $D/coda.jsonl && : > $Q; }
cat $D/nuovi.jsonl $D/ripasso.jsonl > $D/dati.jsonl
# la coda del pod NON si impara senza controllo (regola: dati verificati prima). CODA=1 per includerla.
if [ "${CODA:-0}" = "1" ]; then [ -s $D/coda.jsonl ] && cat $D/coda.jsonl >> $D/dati.jsonl
else [ -s $D/coda.jsonl ] && cat $D/coda.jsonl >> $B/coda_da_verificare.jsonl; : > $D/coda.jsonl; fi
dico "esempi: $(wc -l < $D/nuovi.jsonl) verificati + $(wc -l < $D/ripasso.jsonl) di ripasso + $(wc -l < $D/coda.jsonl 2>/dev/null || echo 0) dalla coda (totale $(wc -l < $D/dati.jsonl))"
python3 -c "import json;t=json.load(open('$D/tempi.json'));t['stima_addestramento']=$(wc -l < $D/dati.jsonl)*${EPOCHE:-2}/2.7+120;json.dump(t,open('$D/tempi.json','w'))"
# tiene sveglio il pod (si spegne dopo un'ora senza chat)
# 3/12/2026: SVEGLIA=0 su Thunder: qui non c'è nessun pod RunPod da tenere sveglio (e non va acceso)
if [ "${SVEGLIA:-1}" = "0" ]; then sleep infinity & SVEGLIA=$!; else
( while true; do curl -s -m 60 -A "$UA" -X POST "$S/api/aehtra/chat" -H 'content-type: application/json' -d '{"messages":[{"role":"user","content":"ciao"}],"max_tokens":3}' > /dev/null; sleep 900; done ) &
SVEGLIA=$!; fi
# se l'esame è cambiato (domande aggiunte o tolte), il «prima» si rifà
MD=$( (cat $D/prova.jsonl; echo "esame-a-gruppi-v1") | md5sum | cut -c1-32)  # 3/12/2026: col modo nuovo d'esame il «prima» si rifà una volta; [ "$(cat $D/esito_prima.md5 2>/dev/null)" = "$MD" ] || rm -f $D/esito_prima.json
fase esame_prima
if [ -f $D/esito_prima.json ]; then dico "prima: $(python3 -c "import json;e=json.load(open('$D/esito_prima.json'));print(f\"{e.get('somma',0)} su {e.get('su',0)} | quotidiano {e.get('quotidiano',0)} su {e.get('quotidiano_su',0)}\")") (dall'esame precedente)"
else VALUTA_PROG=$D/valuta_prog python3 aehtra_valuta.py $D/prova.jsonl $D/esito_prima.json >> $D/log.txt 2>&1; dico "prima: $(tail -1 $D/log.txt)"; fi; echo $MD > $D/esito_prima.md5
# 3/12/2026 (visto su Thunder): se l'esame «prima» dà zero su tutto, Surrexi non ha risposto davvero
# (errore del server): non si addestra, altrimenti qualunque risultato «dopo» verrebbe tenuto e salvato.
ZERO=$(python3 -c "import json;e=json.load(open('$D/esito_prima.json'));print(1 if e.get('somma',0)+e.get('quotidiano',0)+e.get('genera',0)==0 else 0)" 2>/dev/null || echo 1)
if [ "$ZERO" = "1" ]; then rm -f $D/esito_prima.json $D/esito_prima.md5; dico "ERRORE: l'esame prima ha dato zero su tutto (Surrexi non risponde bene): non addestro. Guarda $B/server.log"; kill $SVEGLIA 2>/dev/null; fine_prog "Errore"; exit 1; fi
PID=$(pgrep -f 'uvicorn aehtra_server:app' | head -1)
if [ -n "$PID" ]; then tr '\0' '\n' < /proc/$PID/environ | grep -E '^(MODELLO|ADATTATORE|AFFINITY_TOKEN|MODELLO_HF|HF_[A-Z_]*)=' > $D/envs; fi
ENVS=$(tr '\n' ' ' < $D/envs)
echo "$ENVS" | grep -q AFFINITY_TOKEN || { dico "ERRORE: variabili di Surrexi non trovate, non tocco nulla"; kill $SVEGLIA; exit 1; }
A=$B/adattatore
if [ "$BERSAGLIO" = "affinity" ]; then
  A=$B/adattatori/affinity; mkdir -p $B/adattatori
  [ -f $A/adapter_config.json ] || { cp -r $B/adattatore $A && dico "adattatore AFFINITY creato come copia di quello di Surrexi"; }
  export VALUTA_STRADA=/enigmi/completions
fi
export $(echo $ENVS | tr ' ' '\n' | grep -E '^(MODELLO|MODELLO_HF|HF_|AFFINITY_TOKEN)' | xargs) 
export MODELLO=${MODELLO:-Qwen/Qwen3.5-9B} ADATTATORE=$A DATI=$D/dati.jsonl EPOCHE=${EPOCHE:-2}
# 16 GB liberi non bastano (visto l'1/12): durante l'addestramento Surrexi resta spenta
riavvia() { pkill -f 'uvicorn aehtra_server:app'; sleep 8; nohup env $ENVS ADATTATORE=$B/adattatore ADATTATORE_AFFINITY=$B/adattatori/affinity python3 -m uvicorn aehtra_server:app --host 0.0.0.0 --port 8000 >> $B/server.log 2>&1 &
  for i in $(seq 1 90); do sleep 10; curl -s -m 5 127.0.0.1:8000/salute | grep -q '"pronto":true' && return 0; done; return 1; }
# copia di sicurezza dell'adattatore attuale: si rimette se il nuovo va peggio o non parte (1/12/2026)
rm -rf $A.precedente; [ -d $A ] && cp -r $A $A.precedente && dico "copia dell'adattatore attuale fatta"
rimetti() { rm -rf $A.scartato; mv $A $A.scartato 2>/dev/null; [ -d $A.precedente ] && cp -r $A.precedente $A; }
# GPU grande (>= 40 GB liberi nel complesso): Surrexi resta accesa durante l'addestramento e si addestra senza checkpointing
MEM=$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | head -1)
# la voce (~5-6 GB) si mette in pausa durante l'addestramento se la scheda non è da 80 GB: con esempi
# lunghi l'addestramento da solo arriva quasi a riempire una A40 (visto il 2/12 con i casi Detective)
if [ "${MEM:-0}" -lt 60000 ] && pgrep -f 'aehtra_voce.py' > /dev/null; then pkill -f 'aehtra_voce.py'; sleep 5; VOCE_PAUSA=1; dico "voce in pausa durante l'addestramento"; fi
# 3/12/2026: con esempi lunghi (gialli Detective, ~3.000 token) anche 80 GB senza checkpointing finiscono la memoria
# (Surrexi accesa + voce + addestramento): sopra i 6.000 caratteri per esempio il checkpointing resta acceso.
LUNGO=$(python3 -c "import sys; print(max((len(r) for r in open(sys.argv[1], encoding='utf-8')), default=0))" $D/dati.jsonl 2>/dev/null)
if [ "${MEM:-0}" -ge 60000 ] && [ "${LUNGO:-0}" -gt 6000 ]; then dico "GPU da ${MEM} MB ma esempi lunghi (${LUNGO} caratteri): Surrexi resta accesa, addestramento con checkpointing"
elif [ "${MEM:-0}" -ge 60000 ]; then export GC=0; dico "GPU da ${MEM} MB: Surrexi resta accesa"
elif [ "${MEM:-0}" -ge 40000 ]; then dico "GPU da ${MEM} MB: Surrexi resta accesa (addestramento con checkpointing)"
else pkill -f 'uvicorn aehtra_server:app'; sleep 8; dico "Surrexi spenta per addestrare"; fi
# 3/12/2026: modo veloce (modello intero + esempi a gruppi); se la prova a 8 passi non riesce si torna al modo di prima
if [ ! -f $D/prova8_veloce_ok ] && [ "${VELOCE:-1}" != "0" ]; then
  PROVA=8 python3 aehtra_addestra.py >> $D/log.txt 2>&1 && touch $D/prova8_veloce_ok || { export VELOCE=0; dico "modo veloce non riuscito nella prova: addestro nel modo di prima"; }
fi
[ "${VELOCE:-1}" != "0" ] || [ -f $D/prova8_ok ] || PROVA=8 python3 aehtra_addestra.py >> $D/log.txt 2>&1 || { dico "ERRORE nella prova a 8 passi: $(tail -3 $D/log.txt | tr '\n' ' ' | cut -c1-300)"; cat $D/coda.jsonl >> $Q 2>/dev/null; rm -f $D/coda.jsonl; riavvia; dico "Surrexi riaccesa senza modifiche"; kill $SVEGLIA; exit 1; }
touch $D/prova8_ok; dico "parto${PEZZO:+ con $PEZZO}"; fase addestramento
python3 aehtra_addestra.py >> $D/log.txt 2>&1
ESITO=$?
# 3/12/2026: se il modo veloce si rompe a metà, si rifà una volta nel modo di prima (partendo dall'adattatore di prima)
if { [ $ESITO -ne 0 ] || [ ! -f $A/adapter_config.json ]; } && [ "${VELOCE:-1}" != "0" ]; then
  dico "modo veloce interrotto: $(tail -2 $D/log.txt | tr '\n' ' ' | cut -c1-200) - rifaccio nel modo di prima"; rimetti; export VELOCE=0
  python3 aehtra_addestra.py >> $D/log.txt 2>&1; ESITO=$?
fi
if [ $ESITO -ne 0 ] || [ ! -f $A/adapter_config.json ]; then dico "ERRORE in addestramento: $(tail -3 $D/log.txt | tr '\n' ' ' | cut -c1-300)"; cat $D/coda.jsonl >> $Q 2>/dev/null; rm -f $D/coda.jsonl; riavvia; dico "Surrexi riaccesa senza modifiche"; kill $SVEGLIA; exit 1; fi
dico "addestramento finito: $(grep passo $D/log.txt | tail -1)"
fase riavvio
if riavvia; then
  fase esame_dopo; VALUTA_PROG=$D/valuta_prog python3 aehtra_valuta.py $D/prova.jsonl $D/esito_dopo.json >> $D/log.txt 2>&1; dico "dopo: $(tail -1 $D/log.txt)"
  P=$(python3 -c "import json;print(json.load(open('$D/esito_prima.json'))['somma'])"); N2=$(python3 -c "import json;print(json.load(open('$D/esito_dopo.json'))['somma'])")
  # esame doppio (1/12/2026): anche le domande di uso comune non devono calare di più di 3
  Q1=$(python3 -c "import json;print(json.load(open('$D/esito_prima.json')).get('quotidiano',0))"); Q2=$(python3 -c "import json;print(json.load(open('$D/esito_dopo.json')).get('quotidiano',0))")
  # 2/12/2026: anche la scrittura (gialli lunghi e lotti di enigmi controllati in automatico) non deve calare di più di 1
  G1=$(python3 -c "import json;print(json.load(open('$D/esito_prima.json')).get('genera',0))"); G2=$(python3 -c "import json;print(json.load(open('$D/esito_dopo.json')).get('genera',0))")
  # ogni esame resta salvato con il suo nome, per vedere quali domande cambiano
  mkdir -p $D/esami; T=$(date +%m%d_%H%M); cp $D/esito_prima.json $D/esami/${T}_${PEZZO:-lotto}_prima.json; cp $D/esito_dopo.json $D/esami/${T}_${PEZZO:-lotto}_dopo.json
  [ "${Q1:-0}" -gt 0 ] && dico "uso comune: $Q1 -> $Q2"
  [ "${G1:-0}" -gt 0 ] || [ "${G2:-0}" -gt 0 ] && dico "scrittura: $G1 -> $G2"
  # 2/12/2026: voti per materia (prima -> dopo), letti dal pannello admin dell'app
  AREE=$(python3 -c "
import json
a=json.load(open('$D/esito_prima.json')).get('quotidiano_aree') or {}; b=json.load(open('$D/esito_dopo.json')).get('quotidiano_aree') or {}
print(', '.join(f'{k} {a.get(k,[0,0])[0]}->{v[0]}/{v[1]}' for k,v in b.items()))" 2>/dev/null); [ -n "$AREE" ] && dico "aree: $AREE"
  if [ "$N2" -lt "$((P-3))" ] || [ "${Q2:-0}" -lt "$((${Q1:-0}-3))" ] || [ "${G2:-0}" -lt "$((${G1:-0}-1))" ]; then dico "${PEZZO:+$PEZZO }PEGGIORATA ($P -> $N2): rimetto l'adattatore di prima"; rimetti; riavvia; dico "tornata alla versione di prima"
  else dico "${PEZZO:+$PEZZO }TENUTA ($P -> $N2)"; cp $D/esito_dopo.json $D/esito_prima.json; fase salvataggio; [ -n "$PEZZO" ] && cat $D/nuovi.jsonl >> $D/fatti.jsonl; if [ "$BERSAGLIO" = "affinity" ]; then rm -rf $B/adattatori/affinity_backup_$(date +%m%d); cp -r $A $B/adattatori/affinity_backup_$(date +%m%d); dico "adattatore AFFINITY tenuto sul pod (copia in adattatori/affinity_backup_$(date +%m%d))"; ( cd $B/script && ADATTATORE=$A ADATTATORE_C=affinity python3 aehtra_adattatore.py salva "AFFINITY $(date +%d/%m) ${PEZZO:-lotto} $P -> $N2" >> $D/log.txt 2>&1 && dico "adattatore AFFINITY salvato sul server" || dico "ATTENZIONE: adattatore AFFINITY non salvato sul server" ); else ( cd $B/script && ADATTATORE=$A python3 aehtra_adattatore.py salva "lotto $(date +%d/%m) ${PEZZO:-01-05} $P -> $N2" >> $D/log.txt 2>&1 && dico "adattatore nuovo salvato sul server" || dico "ATTENZIONE: adattatore non salvato sul server" ); cat $D/coda.jsonl >> $B/feedback/esempi_imparati.jsonl 2>/dev/null; cat $D/nuovi.jsonl >> $B/feedback/esempi_imparati.jsonl; fi; rm -f $D/coda.jsonl
    # i file dell'app addestrati non si ripropongono
    if [ "$PEZZO" = "caricati" ]; then for i in $(cat $D/caricati_ids); do curl -s -m 15 -A "$UA" -X POST "$S/api/aehtra/dati-esito?k=$(TOKQ)" -H 'content-type: application/json' -d "{\"id\":\"$i\",\"azione\":\"addestrato\"}" > /dev/null; done; dico "file dell'app segnati come addestrati"; fi; fi
else dico "ERRORE: Surrexi non riparte con l'adattatore nuovo, rimetto quello di prima"; rimetti; riavvia; fi
kill $SVEGLIA; riaccendi_voce; fine_prog "Finito"; dico "FINE${PEZZO:+ pezzo $PEZZO}"
