#!/usr/bin/env python3
"""Valutazione prima/dopo di un adattatore: perdita media sugli esempi di PROVA (mai visti in addestramento)
con l'adattatore spento (Mira di oggi) e acceso (Mira nuova).
- COMPITO: esempi di prova del giro (enigmi, casi, correzioni) → deve SCENDERE;
- CONTROLLO: set fisso di chat generica nelle 6 lingue → non deve salire più del 3% (Mira non deve peggiorare
  in quello che sa già fare).
Esito in ADATTATORE/valutazione.json con "promosso": true/false. Un adattatore bocciato resta salvato e nel backup,
ma non va su llama-server e il giro dopo riparte dall'ultimo promosso.
Variabili: MODELLO, ADATTATORE, COMPITO (jsonl), CONTROLLO (jsonl), MAX_TOKEN, NGRAM_CPU, MAX_ESEMPI (default 80)
"""
import json, os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
os.environ.setdefault("DATI", "")
import addestra_mira as A
A.SENZA_PENSIERO = "maschera"   # qui si misura solo la perdita sulla risposta, anche per esempi senza ragionamento
import torch
from peft import PeftModel

ADATT = os.environ["ADATTATORE"]
N = int(os.environ.get("MAX_ESEMPI", "80"))


def perdite(modello, file):
    A.DATI = [file]
    tot, n = 0.0, 0
    with torch.no_grad():
        for ids, lab in A.esempi():
            tot += modello(input_ids=ids.to("cuda:0"), labels=lab.to("cuda:0")).loss.item(); n += 1
            if n >= N:
                break
    return round(tot / max(n, 1), 4), n


def main():
    os.environ["PARTENZA"] = ""
    A.PARTENZA = ""
    base = A.Qwen4MoeForConditionalGeneration.from_pretrained(
        A.MODELLO, dtype=torch.bfloat16, experts_implementation="eager", **A.mappa_dispositivi())
    p = PeftModel.from_pretrained(base, ADATT); p.eval()
    esito = {"adattatore": ADATT, "ora": time.strftime("%Y-%m-%d %H:%M:%S")}
    for nome in ("COMPITO", "CONTROLLO"):
        f = os.environ.get(nome)
        if not f or not os.path.exists(f):
            continue
        with p.disable_adapter():
            prima = perdite(p, f)
        dopo = perdite(p, f)
        esito[nome.lower()] = {"prima": prima[0], "dopo": dopo[0], "esempi": dopo[1]}
    c, k = esito.get("compito"), esito.get("controllo")
    esito["promosso"] = bool(c and c["dopo"] < c["prima"] and (not k or k["dopo"] <= k["prima"] * 1.03))
    json.dump(esito, open(os.path.join(ADATT, "valutazione.json"), "w"), indent=1)
    print(json.dumps(esito))


if __name__ == "__main__":
    main()
