"""
Gateway del pod (porta 8000), dal 15/12/2026 solo per Mira (Qwen4-35B-A3B su llama-server).

Il vecchio modello di Surrexi (Qwen3.5-9B + adattatori «aethra» e «affinity», prima Qwen3-8B) è stato tolto:
niente più caricamento del modello, chat classica, enigmi e lotti di riaddestramento. Qui restano:
  GET  /salute                         controllo rapido (usato dagli script di avvio)
  /v1/surrexi2/*                       chat, immagini, video e significato di Mira (via surrexi2_proxy_vision.py)
  POST /v1/audio/speech[/flusso]       la voce di Mira (aehtra_voce.py, Qwen3-TTS)
"""
import json
import os
import shutil
import urllib.error
import urllib.request

from fastapi import FastAPI, Response, Request
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

app = FastAPI()
if os.environ.get("SURREXI_THUNDER_PATH"):
    @app.middleware("http")
    async def ingresso_thunder(req: Request, call_next):
        path = req.scope["path"]
        accesso = "/" + os.environ["SURREXI_THUNDER_PATH"]
        if path.startswith(accesso + "/"):
            path = path[len(accesso):]
            if path not in {"/salute", "/v1/audio/speech", "/v1/audio/speech/flusso",
                            "/voce/riferimento.wav", "/voce/riferimento.txt"}:
                return Response(status_code=404)
            req.scope["path"] = path
            req.scope["raw_path"] = path.encode()
        elif path == "/salute" and req.client and req.client.host == "127.0.0.1":
            pass
        elif path not in {"/v1/surrexi2/pronto", "/v1/surrexi2/completions", "/v1/surrexi2/immagini", "/v1/surrexi2/significato",
                          "/v1/surrexi2/video"}:
            return Response(status_code=404)
        return await call_next(req)

if os.environ.get("RUNPOD_POD_ID") or os.environ.get("SURREXI_DUALE") == "1":
    @app.get("/v1/surrexi2/gateway")
    def gateway_chat2():
        return {"gateway": "surrexi2"}

    @app.get("/v1/surrexi2/pronto")
    def pronto_duale(req: Request):
        import hmac
        token = os.environ.get("SURREXI2_TOKEN", "")
        if not token or not hmac.compare_digest(token, req.headers.get("x-surrexi2-token", "")):
            return Response(status_code=403)
        qwen4 = False
        try:
            with urllib.request.urlopen("http://127.0.0.1:8086/v1/models", timeout=3) as r:
                modelli = json.load(r).get("data", [])
            qwen4 = any(m.get("id") == "Qwen4-35B-A3B" for m in modelli)
        except (OSError, ValueError):
            pass
        if qwen4:
            return {"qwen4": True}
        return Response(status_code=503)

    @app.post("/v1/surrexi2/completions")
    async def seconda_chat(req: Request):
        # Il download può essere ancora in corso quando la chat classica parte.
        try:
            from surrexi2_proxy_vision import chat_surrexi2
        except ImportError:
            return Response(status_code=503, content="Gateway Surrexi 2.0 in preparazione.")
        return await chat_surrexi2(req, req.headers.get("x-surrexi2-token", ""))

    @app.post("/v1/surrexi2/immagini")
    async def immagini_duale(req: Request):
        # FLUX gira in un processo a parte (mira_immagini.py): se manca, risponde 503 e la chat non ne risente.
        try:
            from surrexi2_proxy_vision import immagine_surrexi2
        except ImportError:
            return Response(status_code=503, content="Immagini in preparazione.")
        return await immagine_surrexi2(req, req.headers.get("x-surrexi2-token", ""))

    @app.post("/v1/surrexi2/video")
    async def video_mira(req: Request):
        # LTX-Video 13B (mira_video.py, porta 8021): solo sulla scheda grande di Thunder.
        try:
            from surrexi2_proxy_vision import video_surrexi2
        except ImportError:
            return Response(status_code=503, content="Gateway Surrexi 2.0 in preparazione.")
        return await video_surrexi2(req, req.headers.get("x-surrexi2-token", ""))

    @app.post("/v1/surrexi2/significato")
    async def significato_mira(req: Request):
        # Vettori per la memoria per significato di Mira (servizio su CPU, porta 8092).
        try:
            from surrexi2_proxy_vision import significato_surrexi2
        except ImportError:
            return Response(status_code=503, content="Gateway Surrexi 2.0 in preparazione.")
        return await significato_surrexi2(req, req.headers.get("x-surrexi2-token", ""))

def _spazio_disco():
    """Spazio libero/totale su /workspace, in GB."""
    try:
        uso = shutil.disk_usage("/workspace")
        return {"liberoGB": round(uso.free / (1024 ** 3), 1), "totaleGB": round(uso.total / (1024 ** 3), 1)}
    except Exception:
        return None


@app.get("/salute")
def salute():
    # «disattivata»: nessun modello classico su questa macchina; fa partire subito gli altri servizi (surrexi2_avvio.sh).
    risposta = {"pronto": False, "errore": None, "motore": None, "disattivata": True}
    risposta["spazioDisco"] = _spazio_disco()
    # Adattatore di Mira scelto all'avvio (g9, oppure base con il motivo): scritto da surrexi2_avvio.sh.
    try:
        with open(os.environ.get("AEHTRA_DIR", "/workspace/aehtra") + "/mira-adattatore.json") as f:
            risposta["adattatore"] = json.load(f)
    except Exception:
        risposta["adattatore"] = None
    risposta["voce"] = _stato_voce()
    return risposta


# --- La voce di Surrexi (30/11/2026) -----------------------------------------
# La sintesi vocale gira in un processo a parte (pod/aehtra_voce.py, ambiente
# Python separato su 127.0.0.1:8765): qui la si inoltra soltanto.
# Porta 8765: la 8001 è già occupata da un servizio dell'immagine RunPod
# (scoperto il 30/11/2026: la voce non riusciva a partire).
VOCE = "http://127.0.0.1:" + os.environ.get("AEHTRA_VOCE_PORTA", "8765")


def _stato_voce():
    try:
        with urllib.request.urlopen(VOCE + "/stato", timeout=2) as r:
            return json.loads(r.read())
    except Exception:
        return {"pronta": False, "errore": "La voce non è ancora partita su questo pod."}


class RichiestaVoce(BaseModel):
    input: str


@app.post("/v1/audio/speech")
def voce(req: RichiestaVoce):
    corpo = json.dumps({"testo": req.input[:600]}).encode("utf-8")
    rq = urllib.request.Request(VOCE + "/parla", data=corpo, headers={"content-type": "application/json"}, method="POST")
    try:
        with urllib.request.urlopen(rq, timeout=90) as r:
            return Response(r.read(), media_type="audio/wav")
    except urllib.error.HTTPError as e:
        return Response(e.read(), status_code=e.code, media_type="application/json")
    except Exception as e:
        return Response(json.dumps({"errore": "La voce non risponde: " + str(e)[:200]}), status_code=503, media_type="application/json")


# 2/12/2026: voce a flusso, i pezzi di audio passano man mano che arrivano (vedi aehtra_voce.py)
@app.post("/v1/audio/speech/flusso")
def voce_flusso(req: RichiestaVoce):
    corpo = json.dumps({"testo": req.input[:600]}).encode("utf-8")
    rq = urllib.request.Request(VOCE + "/parla_flusso", data=corpo, headers={"content-type": "application/json"}, method="POST")
    try:
        r = urllib.request.urlopen(rq, timeout=90)
    except urllib.error.HTTPError as e:
        return Response(e.read(), status_code=e.code, media_type="application/json")
    except Exception as e:
        return Response(json.dumps({"errore": "La voce non risponde: " + str(e)[:200]}), status_code=503, media_type="application/json")

    def pezzi():
        with r:
            while True:
                b = r.read1(9600)
                if not b:
                    break
                yield b

    return StreamingResponse(pezzi(), media_type="audio/pcm", headers={"x-campioni": r.headers.get("x-campioni", "24000")})


@app.get("/voce/riferimento.wav")
def voce_riferimento_wav():
    try:
        with urllib.request.urlopen(VOCE + "/riferimento.wav", timeout=10) as r:
            return Response(r.read(), media_type="audio/wav")
    except Exception:
        return Response(status_code=404)


@app.get("/voce/riferimento.txt")
def voce_riferimento_txt():
    try:
        with urllib.request.urlopen(VOCE + "/riferimento.txt", timeout=10) as r:
            return Response(r.read(), media_type="text/plain; charset=utf-8")
    except Exception:
        return Response(status_code=404)
