#!/usr/bin/env python3
"""Esame di Mira per il programma «Addestra Mira» (PC di Andrei, 13/12/2026).

Le domande sono SOLO quelle dei file d'esame caricati da Andrei (dati/esame.jsonl, preparato dal programma):
una riga = {"id": ..., "messages": [...], "max_token": opzionale}. Qui si fanno le domande a llama-server
(porta 8099, pensiero acceso come nell'app) e si salvano le risposte; i punteggi li calcola il programma sul PC,
confrontandole con le risposte attese del file.

Uso: esame_mira.py esame.jsonl risposte.jsonl file_avanzamento
Variabili: LLAMA (http://127.0.0.1:8099; con più schede un elenco separato da virgole, una llama-server per scheda:
le domande vengono distribuite a turno), PARALLELI (4 per scheda), MAX_RISPOSTA (8000 token)
"""
import json, os, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor

LLAMI = [x.strip().rstrip("/") for x in os.environ.get("LLAMA", "http://127.0.0.1:8099").split(",") if x.strip()]
PARALLELI = int(os.environ.get("PARALLELI", "4"))
MAX = int(os.environ.get("MAX_RISPOSTA", "8000"))


def chiedi(coppia):
    n, r = coppia
    llama = LLAMI[n % len(LLAMI)]
    corpo = {"messages": r["messages"], "max_tokens": int(r.get("max_token") or MAX), "temperature": 0.6, "top_p": 0.95,
             "chat_template_kwargs": {"enable_thinking": True}}
    try:
        req = urllib.request.Request(llama + "/v1/chat/completions", json.dumps(corpo).encode(),
                                     {"content-type": "application/json"})
        with urllib.request.urlopen(req, timeout=3600) as h:
            c = json.load(h)["choices"][0]
        m = c["message"]
        return {"id": r["id"], "risposta": (m.get("content") or "").strip(),
                "pensiero": (m.get("reasoning_content") or "").strip()[:4000], "fine": c.get("finish_reason")}
    except Exception as e:  # noqa: BLE001
        return {"id": r["id"], "risposta": "", "pensiero": "", "fine": "errore", "errore": f"{type(e).__name__}: {e}"[:200]}


def main():
    domande = [json.loads(x) for x in open(sys.argv[1], encoding="utf-8") if x.strip()]
    avanza = sys.argv[3]
    open(avanza, "w").write(f"0 {len(domande)}")
    fatte = 0
    with open(sys.argv[2], "w", encoding="utf-8") as out, ThreadPoolExecutor(PARALLELI) as ex:
        for esito in ex.map(chiedi, enumerate(domande)):
            out.write(json.dumps(esito, ensure_ascii=False) + "\n"); out.flush()
            fatte += 1
            open(avanza, "w").write(f"{fatte} {len(domande)}")
    errori = sum(1 for x in open(sys.argv[2], encoding="utf-8") if '"fine": "errore"' in x)
    print(json.dumps({"domande": len(domande), "errori": errori}))
    sys.exit(1 if domande and errori == len(domande) else 0)


if __name__ == "__main__":
    main()
