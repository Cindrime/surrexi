#!/usr/bin/env python3
"""Aggiunge il ragionamento agli esempi che non ce l'hanno, così l'addestramento usa lo STESSO formato
dell'inferenza (<think>ragionamento</think> risposta).

Perché (8/12/2026): addestrata su esempi con pensiero vuoto, Mira ha imparato a scrivere la risposta dentro
<think> e a chiudere subito (risposte vuote o cortissime). Qui la Mira di base (llama-server SENZA adattatore)
ragiona sulla domanda; il suo ragionamento viene messo accanto alla risposta di riferimento dell'esempio.

Filtro di coerenza: se la risposta di riferimento è breve (fatti, numeri, correzioni), si tiene l'esempio solo
se la risposta della Mira di base la contiene (o viceversa): un ragionamento che arriva altrove insegnerebbe a
contraddirsi. Le risposte lunghe (chat, storie, casi) si tengono sempre. Gli esempi scartati vanno in SCARTI
(non si perdono: restano nel lotto del giro e nel backup).

Uso: aggiungi_pensiero.py ingresso.jsonl uscita.jsonl
Variabili: LLAMA (default http://127.0.0.1:8099), PARALLELI (4), PENSIERO_MAX (token, 1024), SCARTI (file)
"""
import json, os, re, sys, unicodedata, urllib.request
from concurrent.futures import ThreadPoolExecutor

LLAMA = os.environ.get("LLAMA", "http://127.0.0.1:8099").rstrip("/")
PARALLELI = int(os.environ.get("PARALLELI", "4"))
MAX = int(os.environ.get("PENSIERO_MAX", "1024"))


def norm(t):
    t = unicodedata.normalize("NFKD", t.lower())
    t = "".join(c for c in t if not unicodedata.combining(c))
    return re.sub(r"[^a-z0-9]+", " ", t).strip()


def chiedi(messaggi):
    corpo = {"messages": messaggi, "max_tokens": MAX + 512, "temperature": 0.6, "top_p": 0.95,
             "chat_template_kwargs": {"enable_thinking": True}}
    req = urllib.request.Request(LLAMA + "/v1/chat/completions", json.dumps(corpo).encode(),
                                 {"content-type": "application/json"})
    with urllib.request.urlopen(req, timeout=900) as r:
        c = json.load(r)["choices"][0]
    m = c["message"]
    return (m.get("reasoning_content") or "").strip(), (m.get("content") or "").strip(), c.get("finish_reason")


def lavora(r):
    msg = r.get("messages") or []
    if not msg or msg[-1]["role"] != "assistant":
        return None, r, "formato"
    if msg[-1].get("reasoning_content"):
        return r, None, None
    try:
        pensiero, risposta, fine = chiedi(msg[:-1])
    except Exception as e:  # noqa: BLE001
        return None, r, f"errore {type(e).__name__}"
    if not pensiero or fine != "stop":
        return None, r, "pensiero vuoto o troppo lungo"
    rif = msg[-1]["content"]
    if len(rif) <= 120:
        a, b = norm(rif), norm(risposta)
        if not a or not (a in b or (b and b in a)):
            return None, r, "ragionamento incoerente con la risposta di riferimento"
    nuovo = dict(r)
    nuovo["messages"] = msg[:-1] + [{**msg[-1], "reasoning_content": pensiero}]
    nuovo["pensiero_da"] = "mira-base"
    return nuovo, None, None


def main():
    ingresso, uscita = sys.argv[1], sys.argv[2]
    righe = [json.loads(x) for x in open(ingresso, encoding="utf-8") if x.strip()]
    scarti = open(os.environ.get("SCARTI", uscita + ".scarti"), "w", encoding="utf-8")
    tenuti, motivi = 0, {}
    with open(uscita, "w", encoding="utf-8") as out, ThreadPoolExecutor(PARALLELI) as ex:
        for buono, cattivo, motivo in ex.map(lavora, righe):
            if buono:
                out.write(json.dumps(buono, ensure_ascii=False) + "\n"); tenuti += 1
            else:
                motivi[motivo] = motivi.get(motivo, 0) + 1
                scarti.write(json.dumps({**cattivo, "scarto": motivo}, ensure_ascii=False) + "\n")
    print(json.dumps({"ingresso": len(righe), "tenuti": tenuti, "scartati": motivi}, ensure_ascii=False))


if __name__ == "__main__":
    main()
