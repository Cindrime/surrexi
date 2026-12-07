#!/usr/bin/env bash
# Allusive (thread «enigmi v2»): produzione degli enigmi classici in 6 lingue con Mira.
# 1) manda nella coda «da approvare» del gioco le 5 parole della prova pilota corrette a mano (semaforo verde);
# 2) produce un gruppo di parole nuove da strumenti/enigmi_nuovi/parole_nuove.json (DA..A in enigmi-gruppo.txt
#    o, se manca, le prime 10) e manda in coda solo gli enigmi internazionali che passano tutti i controlli.
# Usa un posto di Mira alla volta. Non cancella file e non riavvia servizi.
# Log: /workspace/allusive-enigmi.log (riassunto); dettagli in /workspace/allusive/lavoro/enigmi_v2_*.
set -uo pipefail
exec >>/workspace/allusive-enigmi.log 2>&1
COMMIT=72fb6da690f16cdfe4c81f98beeb368e69128570
DA=${DA:-0}; A=${A:-10}
echo "=== avvio $(date -u) gruppo $DA-$A"
cd /workspace/allusive/lavoro || exit 0
if pgrep -f 'enigmi_v2.py parole_nuove' >/dev/null; then echo "già in corso, esco"; exit 0; fi
R=https://raw.githubusercontent.com/Cindrime/Affinity/$COMMIT
for f in strumenti/mira/enigmi_v2.py strumenti/mira/enigmi_v2_resoconto.py strumenti/mira/lotti/v2_pilota.json; do
  b=$(basename "$f"); curl -sfL -o "$b.nuovo" "$R/$f" && mv "$b.nuovo" "$b" || echo "download fallito: $f"
done
curl -sfL -o parole_nuove.json.nuovo "https://raw.githubusercontent.com/Cindrime/Affinity/main/strumenti/enigmi_nuovi/parole_nuove.json" && mv parole_nuove.json.nuovo parole_nuove.json || echo "download fallito: parole_nuove.json"
md5sum enigmi_v2.py v2_pilota.json parole_nuove.json
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
echo "token del gioco: ${#AFFINITY_TOKEN} caratteri"
curl -s -m 5 127.0.0.1:8086/health; echo
if [[ ! -f enigmi_v2_pilota_inviato.json ]]; then
  echo "--- prova pilota nella coda dell'admin"
  python3 enigmi_v2.py --invia-lotto v2_pilota.json | tee enigmi_v2_pilota_inviato.json
fi
N=$(printf '%03d-%03d' "$DA" "$A")
echo "--- produzione $N $(date -u)"
ENIGMI_V2_AVANZAMENTO=enigmi_v2_avanzamento_$N.json INVIA=1 nice -n 10 \
  python3 enigmi_v2.py parole_nuove.json - enigmi_v2_prod_$N.json "$DA" "$A" > enigmi_v2_prod_$N.log 2>&1
tail -n 3 enigmi_v2_prod_$N.log
python3 enigmi_v2_resoconto.py enigmi_v2_prod_$N.json enigmi_v2_prod_$N.md && echo "resoconto enigmi_v2_prod_$N.md"
python3 - "$N" <<'PY'
import json, sys
n = sys.argv[1]
d = json.load(open(f"enigmi_v2_prod_{n}.json"))
for k, v in d.items():
    ok = [l for l, x in v.get("versioni", {}).items() if not x.get("scartata")]
    print(f"{k}: completo={v.get('completo')} portata={v.get('portata')} lingue ok={','.join(ok)} invio={json.dumps(v.get('invio'))[:80]} motivo={(v.get('motivo') or v.get('motivoPortata') or '')[:160]}")
print("completi:", sum(1 for v in d.values() if v.get("completo")), "su", len(d))
PY
echo "fine $(date -u)"
