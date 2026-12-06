"""Memoria per significato di Mira (6/12/2026): vettori di testo su CPU con BAAI/bge-m3.

Gira nel suo ambiente Python (/workspace/mira-significato/venv), separato da quello del
gateway, e ascolta solo su 127.0.0.1. Non salva nulla: riceve testi e restituisce vettori.
Le chat e le voci restano sul telefono, che confronta i vettori da solo.

    POST /vettori {"testi": ["..."]}  ->  {"dim": 1024, "vettori": ["<base64 int8>", ...]}
    GET  /salute                      ->  {"pronto": true, "modello": "..."}

I vettori sono normalizzati e ridotti a int8 (valore * 127): 1 kB per testo invece di 4 kB,
con un errore trascurabile sul coseno.
"""
import base64
import os
import threading

import numpy as np
import torch
from fastapi import FastAPI
from fastapi.responses import JSONResponse

CARTELLA = os.environ.get("MIRA_SIGNIFICATO_DIR", "/workspace/mira-significato")
MODELLO = os.environ.get("MIRA_SIGNIFICATO_MODELLO", "BAAI/bge-m3")
# «cuda» solo sulla scheda grande di Thunder (surrexi2_significato.sh): circa 2,3 GB di memoria
# video, pesi in fp32 come sulla CPU così i vettori già salvati sul telefono restano confrontabili.
DISPOSITIVO = os.environ.get("MIRA_SIGNIFICATO_DEVICE", "cpu")
# Due thread a priorità bassa: il pod ha circa 7,65 core e llama-server ne usa 6.
torch.set_num_threads(int(os.environ.get("MIRA_SIGNIFICATO_THREAD", "2")))
MAX_TESTI = 32
MAX_CARATTERI = 2000

app = FastAPI()
_stato = {"modello": None, "errore": None}
_blocco = threading.Lock()


def _carica():
    try:
        from sentence_transformers import SentenceTransformer
        m = SentenceTransformer(MODELLO, device=DISPOSITIVO, cache_folder=os.path.join(CARTELLA, "hf"))
        m.max_seq_length = 512
        m.encode(["prova"], normalize_embeddings=True)
        _stato["modello"] = m
    except Exception as e:  # visibile in /salute
        _stato["errore"] = f"{type(e).__name__}: {e}"[:300]


threading.Thread(target=_carica, daemon=True).start()


def comprimi(v):
    q = np.clip(np.rint(np.asarray(v, dtype=np.float32) * 127), -127, 127).astype(np.int8)
    return base64.b64encode(q.tobytes()).decode("ascii")


@app.get("/salute")
def salute():
    return {"pronto": _stato["modello"] is not None, "errore": _stato["errore"], "modello": MODELLO,
            "dispositivo": DISPOSITIVO}


@app.post("/vettori")
def vettori(dati: dict):
    testi = dati.get("testi") if isinstance(dati, dict) else None
    if (not isinstance(testi, list) or not 1 <= len(testi) <= MAX_TESTI or
            not all(isinstance(t, str) and t.strip() for t in testi)):
        return JSONResponse({"errore": "Servono da 1 a 32 testi."}, status_code=400)
    m = _stato["modello"]
    if m is None:
        return JSONResponse({"errore": "Memoria per significato in preparazione."}, status_code=503)
    with _blocco, torch.inference_mode():
        v = m.encode([t[:MAX_CARATTERI] for t in testi], normalize_embeddings=True, batch_size=16)
    return {"dim": int(v.shape[1]), "vettori": [comprimi(x) for x in v]}
