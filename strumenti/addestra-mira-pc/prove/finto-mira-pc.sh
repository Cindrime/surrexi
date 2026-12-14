#!/bin/bash
# Finto lato macchina per le prove (vedi prove/finta-macchina): stessi file e stesso progresso.json di mira-pc.sh.
R=/workspace/r; P=$R/pc; mkdir -p $P/log $R/dati $R/adattatori
INIZIO=$(date +%s); NG=$(cat /tmp/finta-schede 2>/dev/null || echo 1)
scrivi() { printf '{"attivo":true,"lavoro":"%s","fase":"%s","fase_n":%d,"fasi":%d,"dettaglio":"%s","percentuale":%s,"inizio":%d,"quando":%d}\n' "$1" "$2" "$3" "$4" "$5" "$6" "$INIZIO" "$(date +%s)" > $P/progresso.json; }
fine() { printf '{"attivo":false,"lavoro":"%s","esito":"%s","messaggio":"%s","fase":"","fase_n":1,"fasi":1,"percentuale":100,"inizio":%d,"quando":%d}\n' "$1" "$2" "$3" "$INIZIO" "$(date +%s)" > $P/progresso.json; }
risposte() { # risposte FILE TESTO
  python3 -c "
import json,sys
for r in open('$R/dati/esame.jsonl'):
    r=json.loads(r); q=r['messages'][-1]['content']
    t=sys.argv[1] if 'capital' in q.lower() else 'Ecco un racconto breve: '+q
    print(json.dumps({'id':r['id'],'risposta':t,'pensiero':'...','fine':'stop'}))" "$2" > "$1"; }
case "$1" in
  prepara) for i in 1 2 3; do scrivi prepara "Modello FP8 per addestrare (60 GB)" 5 6 "$((i*20)) GB scaricati su ~60 GB" $((60+i*10)); sleep 4; done; touch $R/PRONTO; fine prepara ok "Macchina pronta: 160G liberi sul disco" ;;
  addestra) G=$R/giri/$4; echo "addestra $* (schede della macchina: $NG)" >> /tmp/finta-chiamate.log; mkdir -p $G/esame-prima $G/esame-dopo; F=$((4+$2))
    scrivi addestra "Esame prima dell'addestramento" 1 $F "Mira com'è adesso" 5; risposte $G/esame-prima/risposte-1.jsonl "Non lo so"; sleep 3
    scrivi addestra "Ragionamento sugli esempi che non ce l'hanno" 2 $F "3 esempi su 6" 50; sleep 3
    for g in $(seq 1 $2); do for p in 1 2 3 4 5; do echo "{\"passo\": $p, \"perdita\": 0.$((80-p*7-g*5)), \"esempi\": $((p*20))}" >> $G/passi-$g.jsonl
      scrivi addestra "Addestramento, giro $g di $2" $((2+g)) $F "$((p*20)) esempi su 100 · perdita 0.$((80-p*7))" $((p*20)); sleep 1; done; mkdir -p $G/adattatore-$g; done
    echo $G/adattatore-$2 > $G/adattatore-finale
    scrivi addestra "Esame dopo l'addestramento" $F $F "stesse domande" 50; risposte $G/esame-dopo/risposte-1.jsonl "Penso sia Roma"; sleep 2
    fine addestra ok "Addestramento finito: $2 giri su 6 esempi" ;;
  esame) E=$R/esami/$3; mkdir -p $E; scrivi esame "Solo esame" 1 1 "" 30; sleep 3
    risposte $E/risposte-0.jsonl "Non lo so"; [ "$2" != nuovo ] && risposte $E/risposte-1.jsonl "Roma"; fine esame ok "Esame finito" ;;
  salva) scrivi salva "Caricamento su Hugging Face" 1 2 "carico giri/" 50; sleep 4; fine salva ok "BACKUP VERIFICATO in mira-addestramento/pc-andrei/$2" ;;
  promuovi) echo "$2" > $R/adattatori/ultimo-promosso; echo ok ;;
  ferma) fine fermato fermato "Fermato da te" ;;
  stato) echo "{\"progresso\":$(cat $P/progresso.json 2>/dev/null || echo null),\"pronto\":$([ -f $R/PRONTO ] && echo true || echo false),\"schede\":$NG,\"gpu\":\"$(seq 1 $NG | sed 's/.*/73 %, 61000 MiB, 81920 MiB/' | paste -sd'|' | sed 's/|/ | /g')\",\"disco\":\"160G liberi su 250G\",\"ultimo_promosso\":\"$(cat $R/adattatori/ultimo-promosso 2>/dev/null)\"}" ;;
esac
