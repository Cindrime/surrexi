#!/usr/bin/env bash
# Allusive (chat casi Detective): serie di casi uno dopo l'altro, un solo posto di Mira.
# 1) rifà la storia del caso «mercato del pesce» (logica già verificata) con la revisora nuova (gravi/lievi);
# 2) tre casi nuovi da zero. Ogni caso promosso va da solo nella coda «da approvare» del gioco (INVIA=1),
# poi viene tradotto in inglese. Non cancella file e non riavvia servizi.
# Log: /workspace/allusive-detective.log
set -uo pipefail
exec >>/workspace/allusive-detective.log 2>&1
COMMIT=82fa627c30c534c5cbe6c8be666803f9137b370a
echo "=== serie3 avvio $(date -u)"
cd /workspace/allusive/lavoro || exit 0
# la serie di prima ha il programma vecchio (contava il «sì» della revisora anche con problemi gravi):
# la fermo dopo il caso in corso, che lascio finire
ps -eo pid,args | grep '[a]llusive-detective-serie2.sh' | awk '{print $1}' | xargs -r kill
while pgrep -f 'detective_v4.py parole' >/dev/null; do sleep 30; done
echo "caso in corso finito $(date -u)"
if pgrep -f 'detective_v4.py parole' >/dev/null || pgrep -f 'detective_en.py' >/dev/null; then echo "già in corso, esco"; exit 0; fi
for f in detective_v3.py detective_v4.py detective_en.py correttore.py esporta_v4.py; do
  curl -sfL -o "$f.nuovo" "https://raw.githubusercontent.com/Cindrime/Affinity/$COMMIT/strumenti/mira/$f" && mv "$f.nuovo" "$f" || echo "download fallito: $f"
done
md5sum detective_v4.py
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
echo "token del gioco: ${#AFFINITY_TOKEN} caratteri"

riassunto() {  # $1 = file del caso
python3 - "$1" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))["tentativi"][-1]
print("parole:", r.get("parole"), "| tempi:", r.get("tempi"))
for k in ("revisione_1", "revisione_2", "revisione_3", "revisione_4"):
    v = r.get(k)
    if v:
        print(k, "ok" if v.get("ok") else "NO", "|", " || ".join("[%s %s] %s" % (p.get("dove"), p.get("gravita", "?"), p.get("descrizione", "")[:120]) for p in v.get("problemi", [])))
print("investigatore con indizi veri:", r.get("investigatore_A", {}).get("colpevole"), r.get("investigatore_A", {}).get("sicurezza"), "giusto:", r.get("investigatore_A", {}).get("giusto"))
print("investigatore cieco:", r.get("investigatore_cieco", {}).get("colpevole"), r.get("investigatore_cieco", {}).get("sicurezza"), "troppo facile:", r.get("investigatore_cieco", {}).get("troppo_facile"))
print("controlli automatici:", r.get("controlli_auto"), "| problemi ossatura:", r.get("problemi_ossatura"))
print("PROMOSSO:", r.get("promosso_it"), "| INVIO:", json.dumps(r.get("invio"))[:200])
PY
}

un_caso() {  # $1 = nome (v8, v9...), $2 = tema, resto = variabili d'ambiente
  local n=$1 tema=$2; shift 2
  echo "--- caso $n «$tema» italiano $(date -u)"
  env "$@" INVIA=1 python3 detective_v4.py parole_comuni_tutte.json casi_$n.json "$tema" > $n.log 2>&1
  tail -n 3 $n.log
  cp -p detective_v4_avanzamento.json detective_${n}_caso.json
  riassunto detective_${n}_caso.json
  python3 esporta_v4.py detective_${n}_caso.json caso_${n}_it.md 0 && echo "esportato caso_${n}_it.md"
  echo "--- caso $n inglese $(date -u)"
  python3 detective_en.py detective_${n}_caso.json 0 > en_$n.log 2>&1
  cp -p caso_en.json caso_${n}_en.json; cp -p caso_en.md caso_${n}_en.md
  python3 - "caso_${n}_en.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
for e in d["esiti"]:
    print("cap", e["capitolo"], e["parola"], "una volta" if e["una_volta"] else "NO", "| strane", e["parole_strane"],
          "| uguale all'italiano", e["equivalenza"].get("equivalenti"), "| glossario mancante", e["glossario_mancante"])
PY
  echo "--- caso $n fine $(date -u)"
}

# il v10 è stato scritto dal programma lento: ne faccio solo riassunto, esportazione e inglese
cp -p detective_v4_avanzamento.json detective_v10_caso.json
riassunto detective_v10_caso.json
python3 esporta_v4.py detective_v10_caso.json caso_v10_it.md 0 && echo "esportato caso_v10_it.md"
python3 detective_en.py detective_v10_caso.json 0 > en_v10.log 2>&1; cp -p caso_en.json caso_v10_en.json; cp -p caso_en.md caso_v10_en.md
un_caso v11 'una cascina di collina durante la vendemmia' TENTATIVI=2 VELOCE=1
un_caso v12 'un treno notturno fermo per la neve in una piccola stazione' TENTATIVI=2 VELOCE=1
un_caso v13 'un faro su un isolotto durante una mareggiata' TENTATIVI=2 VELOCE=1
echo "=== serie3 fine $(date -u)"
