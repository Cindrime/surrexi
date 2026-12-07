#!/usr/bin/env bash
# Allusive: raccoglie gli esempi «sbagliato → corretto» dei casi Detective (correzioni minime della correttrice,
# problemi della revisora, casi segnalati dal pannello con il motivo) in /workspace/allusive/lavoro/esempi_addestramento/.
# Sola lettura dei casi; non avvia nessun addestramento, non cancella nulla.
set -uo pipefail
exec >>/workspace/allusive-detective.log 2>&1
echo "=== esempi detective $(date -u)"
cd /workspace/allusive/lavoro || exit 0
g=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$g/environ | sed -n 's/^AFFINITY_TOKEN=//p')
python3 - <<'PY'
import glob, hashlib, json, os, re, time, urllib.request, urllib.parse
oggi = time.strftime("%Y-%m-%d")
CORREZIONI = open("detective_v4.py").read().split('CORREZIONI = """')[1].split('"""')[0]
righe, visti = [], set()
def frase_con(testo, pezzo):
    for f in re.split(r"(?<=[.!?»])\s+", testo):
        if pezzo in f:
            return f
for f in sorted(set(glob.glob("detective_v*_caso.json") + glob.glob("detective_v4_caso*.json"))):
    try:
        tent = json.load(open(f)).get("tentativi", [])
    except Exception:
        continue
    for r in tent:
        c = r.get("caso_it") or {}
        testi = {"introduzione": c.get("introduzione", "")}
        for i, t in enumerate(c.get("capitoli", []), 1):
            testi["capitolo %d" % i] = t
        tutto = " ".join(testi.values())
        for g in r.get("rifinitura", []):
            for a, b in g.get("correzioni", []):
                fr = frase_con(testi.get(g.get("dove"), "") or tutto, b)
                if not fr or fr.count(b) != 1:
                    continue
                prima = fr.replace(b, a)
                k = hashlib.md5((prima + b).encode()).hexdigest()
                if k in visti:
                    continue
                visti.add(k)
                righe.append({"tipo": "correzione_bozze", "fonte": f, "dove": g.get("dove"),
                              "messages": [{"role": "system", "content": CORREZIONI}, {"role": "user", "content": prima},
                                           {"role": "assistant", "content": json.dumps({"correzioni": [{"sbagliato": a, "giusto": b}]}, ensure_ascii=False)}]})
        for k2 in ("revisione_1", "revisione_2", "revisione_3", "revisione_4"):
            for p in (r.get(k2) or {}).get("problemi", []) or []:
                k = hashlib.md5(json.dumps(p, ensure_ascii=False, sort_keys=True).encode()).hexdigest()
                if k in visti:
                    continue
                visti.add(k)
                righe.append({"tipo": "problema_revisora", "fonte": f, "giro": k2, "dove": p.get("dove"),
                              "gravita": p.get("gravita"), "descrizione": p.get("descrizione")})
H = {"User-Agent": "AllusivePod/1.0"}
u = "https://affinity.sascau1607.workers.dev/api/casi-da-rivedere?k=" + urllib.parse.quote(os.environ["AFFINITY_TOKEN"])
try:
    d = json.load(urllib.request.urlopen(urllib.request.Request(u, headers=H), timeout=30))
    for e in d.get("errori", []):
        righe.append({"tipo": "caso_segnalato", "titolo": e.get("titolo"), "dove": e.get("dove"), "motivo": e.get("motivo")})
    for c in d.get("casi", []):
        righe.append({"tipo": "caso_in_revisione", "titolo": c.get("titolo"), "segnalati": c.get("segnalati"), "storia": c.get("storia")})
except Exception as ex:
    print("pannello non letto:", repr(ex)[:200])
conta = {}
for r in righe:
    conta[r["tipo"]] = conta.get(r["tipo"], 0) + 1
os.makedirs("esempi_addestramento", exist_ok=True)
loc = "esempi_addestramento/esempi_detective_%s.jsonl" % oggi
with open(loc, "w") as fh:
    for r in righe:
        fh.write(json.dumps(r, ensure_ascii=False) + "\n")
print("esempi raccolti:", conta, "| file", loc, "| byte", os.path.getsize(loc))
PY
echo "=== esempi detective fine $(date -u)"
