#!/usr/bin/env python3
"""Avanzamento del lotto in percentuale, con l'ora di fine stimata (1/12/2026).
Lo chiama lotto.sh ogni 20 secondi e manda il JSON stampato al server
(/api/aehtra/lotto-progresso), che lo mostra nel pannello admin dell'app.

Legge:
  lotto/fase        «nome inizio(epoch)» della fase in corso
  lotto/tempi.json  inizio di ogni fase già passata e durata misurata degli esami
  lotto/valuta_prog «fatte totale» delle domande d'esame
  lotto/log.txt     righe «passo a/b ... restano r min» dell'addestramento (dal byte segnato in fase)
"""
import json, os, re, sys, time

D = sys.argv[1] if len(sys.argv) > 1 else "/workspace/aehtra/lotto"
# peso di ogni fase sulla barra (somma 100) e durata stimata in secondi quando non c'è di meglio
FASI = [("preparazione", 2, 60), ("esame_prima", 12, 420), ("addestramento", 66, 900),
        ("riavvio", 4, 180), ("esame_dopo", 10, 420), ("salvataggio", 6, 420)]
NOMI = {"preparazione": "Preparazione", "esame_prima": "Esame prima", "addestramento": "Addestramento",
        "riavvio": "Riavvio di Surrexi", "esame_dopo": "Esame dopo", "salvataggio": "Salvataggio sul server"}


def leggi(p, d=""):
    try:
        return open(p, encoding="utf-8").read()
    except OSError:
        return d


ora = time.time()
f = leggi(D + "/fase").split()
if not f:
    print(json.dumps({"attivo": False}))
    sys.exit()
fase, inizio = f[0], float(f[1])
byte_log = int(f[2]) if len(f) > 2 else 0
try:
    tempi = json.loads(leggi(D + "/tempi.json", "{}") or "{}")
except ValueError:
    tempi = {}
nomi = [x[0] for x in FASI]
i = nomi.index(fase) if fase in nomi else 0
trascorso = ora - inizio

# quanto manca alla fase in corso, e quanto è fatta (0-1)
fatto, resta = 0.0, None
dettaglio = ""
if fase.startswith("esame"):
    v = leggi(D + "/valuta_prog").split()
    if len(v) == 2 and int(v[1]) > 0:
        a, b = int(v[0]), int(v[1])
        fatto = a / b
        if a:
            resta = trascorso / a * (b - a)
        dettaglio = f"domanda {a} di {b}"
elif fase == "addestramento":
    log = leggi(D + "/log.txt")[byte_log:]
    m = re.findall(r"passo (\d+)/(\d+).*?restano ([\d.]+) min", log)
    if m:
        a, b, r = int(m[-1][0]), int(m[-1][1]), float(m[-1][2])
        fatto, resta = a / b, r * 60
        dettaglio = f"passo {a} di {b}"
    else:
        dettaglio = "caricamento del modello"
if resta is None:
    stima = tempi.get("stima_" + fase) or dict((x[0], x[2]) for x in FASI)[fase]
    fatto = max(fatto, min(0.95, trascorso / stima))
    resta = max(30, stima - trascorso)

# fasi successive: stima misurata (esame dopo = esame prima) o quella di base
dopo = 0
for nome, _, base in FASI[i + 1:]:
    dopo += tempi.get("stima_" + nome) or (tempi.get("durata_esame_prima") if nome == "esame_dopo" else None) or base

perc = sum(x[1] for x in FASI[:i]) + FASI[i][1] * min(1.0, fatto)
fine = ora + resta + dopo
print(json.dumps({
    "attivo": True, "fase": NOMI.get(fase, fase), "fase_n": i + 1, "fasi": len(FASI),
    "percentuale": round(perc, 1), "dettaglio": dettaglio,
    "restano_min": round((resta + dopo) / 60, 1), "fine_stimata": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(fine)),
    "pezzo": os.environ.get("PEZZO", ""),
}))
