#!/usr/bin/env bash
# Allusive (chat enigmi e casi Detective): riscrive in italiano il caso «mercato del pesce» riusando la logica già verificata
# (detective_v4_caso3.json), lo manda nella coda «da approvare» del gioco solo se passa tutti i controlli, poi lo traduce
# in inglese con glossario e correzioni minime. Usa un solo posto di Mira. Non cancella file e non riavvia servizi:
# i risultati vecchi vengono copiati con un nome nuovo prima di essere riscritti.
# Log: /workspace/allusive-detective.log (riassunto); dettagli in /workspace/allusive/lavoro.
set -uo pipefail
exec >>/workspace/allusive-detective.log 2>&1
COMMIT=43818524563a70e1a7841a1e1cbd881609863c77
echo "=== avvio $(date -u)"
cd /workspace/allusive/lavoro || exit 0
if pgrep -f 'detective_v4.py parole' >/dev/null || pgrep -f 'detective_en.py' >/dev/null; then echo "già in corso, esco"; exit 0; fi
for f in detective_v3.py detective_v4.py detective_en.py correttore.py esporta_v4.py; do
  curl -sfL -o "$f.nuovo" "https://raw.githubusercontent.com/Cindrime/Affinity/$COMMIT/strumenti/mira/$f" && mv "$f.nuovo" "$f" || echo "download fallito: $f"
done
md5sum detective_v4.py detective_en.py correttore.py
s=$(date -u +%H%M)
for f in caso_en.json caso_en.md detective_v4_avanzamento.json; do [[ -f $f ]] && cp -p "$f" "${f%.*}_prima_$s.${f##*.}"; done
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
echo "token del gioco: ${#AFFINITY_TOKEN} caratteri"
echo "--- italiano $(date -u)"
RIPRENDI=detective_v4_caso3.json RIPRENDI_STORIA=1 INVIA=1 TENTATIVI=1 \
  python3 detective_v4.py parole_comuni_tutte.json casi_v5.json 'un mercato del pesce in un porto all alba' > v5.log 2>&1
tail -n 5 v5.log
cp -p detective_v4_avanzamento.json detective_v5_caso.json
python3 - <<'PY'
import json
r = json.load(open("detective_v5_caso.json"))["tentativi"][0]
print("parole:", r.get("parole"), "| aiuti:", r.get("aiuti"))
print("tempi:", r.get("tempi"))
for k in ("revisione_1", "revisione_2", "revisione_3"):
    v = r.get(k)
    if v:
        print(k, "ok" if v.get("ok") else "NO", "|", " || ".join("[%s] %s" % (p.get("dove"), p.get("descrizione", "")[:140]) for p in v.get("problemi", [])))
print("rifinitura:", sum(len(g["correzioni"]) for g in r.get("rifinitura", [])), "correzioni")
print("investigatore con indizi veri:", r.get("investigatore_A", {}).get("colpevole"), r.get("investigatore_A", {}).get("sicurezza"))
print("investigatore cieco:", r.get("investigatore_cieco"))
print("controlli automatici:", r.get("controlli_auto"))
print("PROMOSSO:", r.get("promosso_it"), "| INVIO:", json.dumps(r.get("invio"))[:200])
PY
python3 esporta_v4.py detective_v5_caso.json caso_v5_it.md 0 && echo "esportato caso_v5_it.md"
echo "--- inglese $(date -u)"
python3 detective_en.py detective_v5_caso.json 0 > en5.log 2>&1
cp -p caso_en.json caso_v5_en.json; cp -p caso_en.md caso_v5_en.md
python3 - <<'PY'
import json
d = json.load(open("caso_v5_en.json"))
print("glossario:", json.dumps(d["caso_en"].get("glossario"), ensure_ascii=False)[:600])
for e in d["esiti"]:
    print("cap", e["capitolo"], e["parola"], "una volta" if e["una_volta"] else "NO", "| strane", e["parole_strane"],
          "| uguale all'italiano", e["equivalenza"].get("equivalenti"), "| glossario mancante", e["glossario_mancante"],
          "| LT rimasti", e["errori_languagetool"], "| correzioni", sum(len(g["correzioni"]) for g in e["rifinitura"]))
PY
echo "fine $(date -u)"
