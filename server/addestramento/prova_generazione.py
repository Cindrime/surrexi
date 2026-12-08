#!/usr/bin/env python3
"""Prova di generazione VERA di un adattatore su llama-server (stesso percorso dell'app: GGUF + --lora).
Domande fisse (domande_fisse.jsonl: aritmetica, orario, poesia, italiano, Detective, indovinello, inglese,
identità), pensiero acceso come nell'app. Ogni domanda due volte: adattatore spento (scala 0 = Mira di oggi)
e acceso (scala 1). Risposte e ragionamenti salvati in USCITA/risposte.md e risposte.jsonl, da leggere.

Controlli automatici su ogni risposta con adattatore: ragionamento presente, risposta NON vuota e fuori da
<think>, finita da sola (finish_reason stop), più i controlli della domanda (cerca, regex, righe, parole).
Promossa solo se: tutti i controlli passano con l'adattatore E non ne passano meno che senza.
Esito in USCITA/generazione.json ("ok": true/false). Uscita 0 se ok, 1 altrimenti.
Uso: prova_generazione.py USCITA   Variabili: LLAMA (http://127.0.0.1:8099), DOMANDE
"""
import json, os, re, sys, urllib.request

QUI = os.path.dirname(os.path.abspath(__file__))
LLAMA = os.environ.get("LLAMA", "http://127.0.0.1:8099").rstrip("/")
DOMANDE = os.environ.get("DOMANDE", os.path.join(QUI, "domande_fisse.jsonl"))


def post(percorso, corpo, timeout=900):
    req = urllib.request.Request(LLAMA + percorso, json.dumps(corpo).encode(), {"content-type": "application/json"})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return json.load(r)


def scala(s):
    post("/lora-adapters", [{"id": 0, "scale": s}], 30)


def chiedi(messaggi):
    c = post("/v1/chat/completions", {"messages": messaggi, "max_tokens": 6000, "temperature": 0.6, "top_p": 0.95,
                                       "chat_template_kwargs": {"enable_thinking": True}})["choices"][0]
    m = c["message"]
    return (m.get("reasoning_content") or "").strip(), (m.get("content") or "").strip(), c.get("finish_reason")


def controlla(d, pensiero, risposta, fine):
    errori = []
    if not pensiero:
        errori.append("nessun ragionamento")
    if not risposta:
        errori.append("risposta vuota (scritta dentro <think>?)")
    if "<think>" in risposta or "</think>" in risposta:
        errori.append("tag del pensiero nella risposta")
    if fine != "stop":
        errori.append(f"non finita da sola ({fine})")
    basso = risposta.lower()
    for c in d.get("cerca", []):
        if c.lower() not in basso:
            errori.append(f"manca «{c}»")
    for rx in d.get("cerca_regex", []):
        if not re.search(rx, basso):
            errori.append(f"non trovo /{rx}/")
    if len([r for r in risposta.splitlines() if r.strip()]) < d.get("min_righe", 0):
        errori.append(f"meno di {d['min_righe']} righe")
    if len(risposta.split()) < d.get("min_parole", 0):
        errori.append(f"meno di {d['min_parole']} parole")
    return errori


def main():
    uscita = sys.argv[1]; os.makedirs(uscita, exist_ok=True)
    domande = [json.loads(x) for x in open(DOMANDE, encoding="utf-8") if x.strip()]
    righe, md = [], ["# Prova di generazione\n"]
    passate = {0: 0, 1: 0}
    for d in domande:
        md.append(f"\n## {d['id']}\n\n**Domanda:** {d['messages'][-1]['content']}\n")
        for s in (0, 1):
            scala(s)
            try:
                pensiero, risposta, fine = chiedi(d["messages"])
            except Exception as e:  # noqa: BLE001
                pensiero, risposta, fine = "", "", f"errore {type(e).__name__}"
            err = controlla(d, pensiero, risposta, fine)
            passate[s] += not err
            nome = "con adattatore" if s else "senza adattatore (Mira di oggi)"
            righe.append({"id": d["id"], "scala": s, "pensiero": pensiero, "risposta": risposta, "fine": fine, "errori": err})
            md.append(f"\n### {nome}: {'OK' if not err else 'NO: ' + '; '.join(err)}\n\n"
                      f"Ragionamento: {len(pensiero)} caratteri\n\n{risposta or '(vuota)'}\n")
    scala(1)
    ok = passate[1] == len(domande) and passate[1] >= passate[0]
    esito = {"ok": ok, "passate_con": passate[1], "passate_senza": passate[0], "domande": len(domande)}
    with open(os.path.join(uscita, "risposte.jsonl"), "w", encoding="utf-8") as f:
        for r in righe:
            f.write(json.dumps(r, ensure_ascii=False) + "\n")
    open(os.path.join(uscita, "risposte.md"), "w", encoding="utf-8").write("\n".join(md))
    json.dump(esito, open(os.path.join(uscita, "generazione.json"), "w"), indent=1)
    print(json.dumps(esito))
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()
