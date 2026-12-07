"""
Video di Mira con LTX-Video 0.9.8 13B distilled (Lightricks), dal 6/12/2026 al posto di Wan 2.2.
Licenza: LTXV Open Weights License 0.X (gratis per chi fattura meno di 10 milioni di dollari l'anno;
vieta tra l'altro di diffondere i contenuti senza dire che sono generati da una macchina).
Andrei ha approvato questa eccezione alla regola Apache/MIT solo per i video.

Gira SOLO sulla scheda grande di Thunder (A100 80 GB): lo avvia video_avvia.sh, che inferenza.sh
lancia soltanto con SURREXI_SCHEDA_GRANDE=1. Su RunPod non viene né installato né avviato, e il
servizio stesso si rifiuta di partire se la scheda ha meno di VIDEO_VRAM_MIN_GB.

Ascolta solo su 127.0.0.1:8021: dall'esterno si passa dal gateway (/v1/surrexi2/video).

Bassa priorità, sempre:
- i pesi (~36 GB) vanno direttamente in VRAM alla prima richiesta e si tolgono dopo SCARICA_DOPO secondi;
- un video parte solo se in VRAM ci sono almeno SERVE_GB liberi, altrimenti resta in coda;
- tra un passo e l'altro, se Mira sta scrivendo (llama-server 8086 ha uno slot al lavoro), il video
  si mette in pausa finché lei non ha finito;
- ogni video finito si salva anche in USCITE, così non si perde se il servizio si riavvia.

  POST /lavori {"prompt": "...", "immagine": "<jpeg/png base64>"?, "larghezza": 1280, "altezza": 704,
                "secondi": 5, "seme": 1}  -> 202 {"lavoro": id, "davanti": n}
  GET  /lavori/{id}  -> video/mp4 quando è pronto, altrimenti 202 {"stato": ..., "passo": n, "di": n}
  GET  /stato
"""
import base64
import io
import json
import os
import queue
import tempfile
import threading
import time
import urllib.request

CORE = max(1, int(os.environ.get("VIDEO_CORE", "2")))
for _v in ("OMP_NUM_THREADS", "MKL_NUM_THREADS", "OPENBLAS_NUM_THREADS"):
    os.environ[_v] = str(CORE)
try:
    os.nice(19 - os.nice(0))
except OSError:
    pass

import torch

torch.set_num_threads(CORE)
from fastapi import FastAPI, Response
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

MODELLO = os.environ.get("VIDEO_MODELLO", "/workspace/video/modelli/ltxv-13b-distilled")
USCITE = os.environ.get("VIDEO_USCITE", "/workspace/video/uscite")
TIENI_FILE = 20
SCARICA_DOPO = int(os.environ.get("VIDEO_SCARICA_DOPO", "120"))  # poi la VRAM torna alle immagini
SERVE_GB = float(os.environ.get("VIDEO_SERVE_GB", "40"))
VRAM_MIN_GB = float(os.environ.get("VIDEO_VRAM_MIN_GB", "70"))
MIRA_SLOTS = os.environ.get("VIDEO_MIRA_SLOTS", "http://127.0.0.1:8086/slots")
PAUSA_SLOT = max(1, int(os.environ.get("VIDEO_PAUSA_SLOT", "3")))
# 7/12/2026: i lavori di Allusive (enigmi e Detective) tengono 2 posti di llama per decine di minuti e il
# video di Andrei è rimasto in pausa all'infinito. Ora la pausa scatta solo con 3 posti occupati e dura al
# massimo PAUSA_MAX secondi per video: poi il video va avanti comunque (gli otto passi durano pochi secondi).
PAUSA_MAX = float(os.environ.get("VIDEO_PAUSA_MAX", "30"))
ATTESA_PASSO = float(os.environ.get("VIDEO_ATTESA_PASSO", "3"))
FPS = 24
GB = 1024 ** 3
NEGATIVO = ("worst quality, inconsistent motion, blurry, jittery, distorted, watermark, text, subtitles, logo, "
            "deformed, extra limbs")
# Passi fissi del modello distillato (documentazione diffusers per LTX-Video 0.9.7/0.9.8 distilled).
PASSI = [1000, 993, 987, 981, 975, 909, 725, 0.03]

app = FastAPI()
_blocco = threading.Lock()
_stato = {"caricato": False, "sulla_gpu": False, "ultimo_uso": 0.0, "video": 0, "errore": None,
          "in_attesa_gpu": False, "in_pausa_per_mira": False}
_m = {}


def scheda_abbastanza_grande():
    if not torch.cuda.is_available():
        return False
    return torch.cuda.get_device_properties(0).total_memory / GB >= VRAM_MIN_GB * 0.95


def _libera_gb():
    libera, _ = torch.cuda.mem_get_info()
    return libera / GB


def mira_occupata(url=MIRA_SLOTS, soglia=None):
    """True se almeno PAUSA_SLOT posti di llama-server stanno generando. Se non risponde si considera libera.
    Su Thunder Mira ha 4 posti e i lavori di Allusive ne tengono occupato spesso uno: con la soglia a 1
    il video resterebbe in pausa per ore."""
    try:
        with urllib.request.urlopen(url, timeout=2) as r:
            slots = json.load(r)
        occupati = sum(1 for s in slots if isinstance(s, dict) and s.get("is_processing"))
        return occupati >= (soglia or PAUSA_SLOT)
    except (OSError, ValueError, TypeError):
        return False


def _carica():
    """Carica i pesi direttamente in VRAM (~36 GB in bf16), senza passare dalla RAM: la macchina ha 64 GB
    in comune con Mira e le immagini, e il caricamento in RAM faceva intervenire l'OOM killer (6/12/2026)."""
    if _stato["caricato"]:
        return True
    if _libera_gb() < SERVE_GB:
        return False
    from diffusers import AutoencoderKLLTXVideo, LTXConditionPipeline, LTXVideoTransformer3DModel
    from transformers import T5EncoderModel
    t0 = time.time()
    su = {"": "cuda"}
    transformer = LTXVideoTransformer3DModel.from_pretrained(MODELLO, subfolder="transformer",
                                                             torch_dtype=torch.bfloat16, device_map=su)
    testo = T5EncoderModel.from_pretrained(MODELLO, subfolder="text_encoder", torch_dtype=torch.bfloat16, device_map=su)
    vae = AutoencoderKLLTXVideo.from_pretrained(MODELLO, subfolder="vae", torch_dtype=torch.bfloat16, device_map=su)
    pipe = LTXConditionPipeline.from_pretrained(MODELLO, transformer=transformer, text_encoder=testo, vae=vae,
                                                torch_dtype=torch.bfloat16)
    pipe.vae.enable_tiling()
    _m["pipe"] = pipe
    _stato["caricato"] = _stato["sulla_gpu"] = True
    print(f"LTX-Video in VRAM in {time.time() - t0:.1f}s ({_libera_gb():.1f} GB liberi)", flush=True)
    return True


def _scarica_gpu():
    # Si toglie tutto, anche dalla RAM: la macchina ha 64 GB in comune con Mira e le immagini.
    _m.clear()
    _stato["caricato"] = _stato["sulla_gpu"] = False
    import gc
    gc.collect()
    torch.cuda.empty_cache()


def _sorvegliante():
    while True:
        time.sleep(15)
        if _stato["caricato"] and time.time() - _stato["ultimo_uso"] > SCARICA_DOPO:
            with _blocco:
                if _stato["caricato"] and time.time() - _stato["ultimo_uso"] > SCARICA_DOPO:
                    _scarica_gpu()
                    print("LTX-Video tolto da RAM e VRAM dopo inattività", flush=True)


def _salva(id, mp4):
    try:
        os.makedirs(USCITE, exist_ok=True)
        with open(os.path.join(USCITE, id + ".mp4"), "wb") as f:
            f.write(mp4)
        vecchi = sorted((os.path.join(USCITE, n) for n in os.listdir(USCITE) if n.endswith(".mp4")), key=os.path.getmtime)
        for v in vecchi[:-TIENI_FILE]:
            os.remove(v)
    except OSError as e:
        print("video non salvato su disco:", e, flush=True)


def _dal_disco(id):
    try:
        with open(os.path.join(USCITE, id + ".mp4"), "rb") as f:
            return f.read()
    except OSError:
        return None


class Richiesta(BaseModel):
    prompt: str = Field(min_length=1, max_length=1500)
    immagine: str | None = Field(None, max_length=12 * 1024 * 1024)
    larghezza: int = Field(1280, ge=256, le=1280)
    altezza: int = Field(704, ge=256, le=1280)
    secondi: float = Field(5, ge=1, le=5)
    passi: int = Field(len(PASSI), ge=1, le=50)  # ignorato: il modello distillato ha passi fissi
    seme: int | None = None
    # Sfondi animati di Allusive (Studio): il video va avanti e torna indietro, così finisce dove
    # comincia (gira in cerchio senza scatti) e si allontana meno dall'immagine di partenza.
    ciclo: bool = False
    qualita: int = Field(6, ge=3, le=8)


def fotogrammi(secondi):
    """LTX-Video vuole 8k+1 fotogrammi."""
    n = int(round(secondi * FPS))
    return max(9, n // 8 * 8 + 1)


def misura(larghezza, altezza):
    """LTX-Video vuole lati multipli di 32."""
    return max(256, larghezza // 32 * 32), max(256, altezza // 32 * 32)


# 7/12/2026: un video chiesto non deve mai perdersi. Ogni richiesta si scrive su disco finché non è
# finita (CODA/<id>.json) e, se il servizio riparte, rientra in coda con lo stesso id: l'app che sta
# aspettando la ritrova. Un errore resta scritto (CODA/<id>.errore) e si rilegge anche dopo un riavvio.
CODA = os.environ.get("VIDEO_CODA", "/workspace/video/coda")


def _scrivi_richiesta(lav):
    try:
        os.makedirs(CODA, exist_ok=True)
        tmp = os.path.join(CODA, lav.id + ".json.tmp")
        with open(tmp, "w") as f:
            json.dump({"id": lav.id, "creato": lav.creato, "r": (lav.r.model_dump() if hasattr(lav.r, "model_dump") else lav.r.dict())}, f)
        os.replace(tmp, os.path.join(CODA, lav.id + ".json"))
    except OSError as e:
        print("richiesta video non scritta su disco:", e, flush=True)


def _chiudi_richiesta(lav):
    try:
        if lav.stato == "errore":
            with open(os.path.join(CODA, lav.id + ".errore"), "w") as f:
                f.write(lav.errore or "")
        os.remove(os.path.join(CODA, lav.id + ".json"))
    except OSError:
        pass


def _errore_dal_disco(id):
    try:
        with open(os.path.join(CODA, id + ".errore")) as f:
            return f.read() or "Non sono riuscita a creare il video."
    except OSError:
        return None


class _Lavoro:
    def __init__(self, r, id=None, creato=None):
        self.id = id or os.urandom(6).hex()
        self.r, self.stato, self.creato = r, "in_coda", creato or time.time()
        self.mp4 = self.errore = None
        self.passo, self.ms, self.seme = 0, None, None
        self.fatto = threading.Event()


_coda = queue.Queue()
_lavori = {}
TIENI_LAVORI = 20


class _Occupata(Exception):
    pass


def _produci(lav):
    r = lav.r
    t0 = time.time()
    if not _carica():
        raise _Occupata()
    _stato["ultimo_uso"] = time.time()
    seme = r.seme if r.seme is not None else int.from_bytes(os.urandom(4), "little")
    w, h = misura(r.larghezza, r.altezza)
    # Dopo una memoria esaurita si riprova una volta a 832x480 (anche il transformer lavora meno).
    if getattr(lav, "ridotto", False):
        w, h = (832, 480) if w >= h else (480, 832)

    pausa = {"s": 0.0}

    def passo(pipe, i, t, kw):
        lav.passo = i + 1
        # Mira ha la precedenza: il video aspetta mentre lei scrive, ma non più di PAUSA_MAX secondi in tutto.
        while pausa["s"] < PAUSA_MAX and mira_occupata():
            _stato["in_pausa_per_mira"] = True
            time.sleep(ATTESA_PASSO)
            pausa["s"] += ATTESA_PASSO
        _stato["in_pausa_per_mira"] = False
        _stato["ultimo_uso"] = time.time()
        return kw

    comuni = dict(prompt=r.prompt, negative_prompt=NEGATIVO, height=h, width=w, num_frames=fotogrammi(r.secondi),
                  timesteps=PASSI, decode_timestep=0.05, decode_noise_scale=0.025, image_cond_noise_scale=0.0,
                  guidance_scale=1.0, guidance_rescale=0.7, frame_rate=FPS,
                  generator=torch.Generator("cpu").manual_seed(seme), callback_on_step_end=passo)
    try:
        with torch.inference_mode():
            if r.immagine:
                from PIL import Image
                from diffusers.pipelines.ltx.pipeline_ltx_condition import LTXVideoCondition
                foto = Image.open(io.BytesIO(base64.b64decode(r.immagine))).convert("RGB").resize((w, h))
                comuni["conditions"] = [LTXVideoCondition(image=foto, frame_index=0)]
            frames = _m["pipe"](**comuni).frames[0]
    except torch.cuda.OutOfMemoryError as e:
        print(f"memoria GPU esaurita a {w}x{h} ({_libera_gb():.1f} GB liberi): {str(e)[:300]}", flush=True)
        _scarica_gpu()
        if getattr(lav, "ridotto", False):
            raise RuntimeError("memoria GPU esaurita anche a misura ridotta")
        lav.ridotto = True
        raise _Occupata()
    from diffusers.utils import export_to_video
    if getattr(r, "ciclo", False):
        frames = list(frames) + list(frames)[-2:0:-1]
    with tempfile.NamedTemporaryFile(suffix=".mp4") as f:
        # Qualità 6 su 10: file più piccolo (~1-2 MB per 5 secondi), viaggia meglio fino al telefono.
        export_to_video(frames, f.name, fps=FPS, quality=getattr(r, "qualita", 6))
        mp4 = open(f.name, "rb").read()
    torch.cuda.empty_cache()
    _stato["ultimo_uso"] = time.time()
    _stato["video"] += 1
    print(f"video {w}x{h} {len(frames)} fotogrammi in {time.time() - t0:.0f}s", flush=True)
    return mp4, int((time.time() - t0) * 1000), seme


def _esecutore():
    while True:
        lav = _coda.get()
        lav.stato = "in_corso"
        while True:
            with _blocco:
                try:
                    lav.mp4, lav.ms, lav.seme = _produci(lav)
                    _salva(lav.id, lav.mp4)
                    lav.stato = "pronto"
                    _chiudi_richiesta(lav)
                    _stato["errore"] = None
                    break
                except _Occupata:
                    _stato["in_attesa_gpu"] = True
                except Exception as e:
                    import traceback
                    traceback.print_exc()
                    lav.stato, lav.errore = "errore", "Non sono riuscita a creare il video: riprova con una richiesta diversa."
                    _stato["errore"] = repr(e)[:500]
                    _chiudi_richiesta(lav)
                    break
            time.sleep(10)
        _stato["in_attesa_gpu"] = False
        lav.fatto.set()


def _accoda(r):
    lav = _Lavoro(r)
    _scrivi_richiesta(lav)
    _lavori[lav.id] = lav
    for vecchio in list(_lavori)[:-TIENI_LAVORI]:
        if _lavori[vecchio].fatto.is_set():
            del _lavori[vecchio]
    _coda.put(lav)
    return lav


def _riprendi_coda():
    """Rimette in coda, in ordine, le richieste rimaste a metà prima di un riavvio."""
    try:
        nomi = [n for n in os.listdir(CODA) if n.endswith(".json")]
    except OSError:
        return
    voci = []
    for n in nomi:
        try:
            with open(os.path.join(CODA, n)) as f:
                d = json.load(f)
            voci.append(_Lavoro(Richiesta(**d["r"]), id=d["id"], creato=d["creato"]))
        except (OSError, ValueError, KeyError, TypeError) as e:
            print("richiesta video illeggibile:", n, e, flush=True)
    for lav in sorted(voci, key=lambda x: x.creato):
        if _dal_disco(lav.id):
            lav.stato = "pronto"
            _chiudi_richiesta(lav)
            continue
        _lavori[lav.id] = lav
        _coda.put(lav)
        print("video ripreso dopo il riavvio:", lav.id, flush=True)


def _davanti(lav):
    return sum(1 for x in _lavori.values() if x.stato in ("in_coda", "in_corso") and x.creato < lav.creato)


def _risposta(lav):
    if lav.stato == "pronto":
        return Response(lav.mp4, media_type="video/mp4",
                        headers={"x-mira-ms": str(lav.ms), "x-mira-seme": str(lav.seme), "x-mira-lavoro": lav.id})
    if lav.stato == "errore":
        return Response(lav.errore, status_code=503)
    return JSONResponse({"lavoro": lav.id, "stato": lav.stato, "davanti": _davanti(lav),
                         "passo": lav.passo, "di": len(PASSI)}, status_code=202,
                        headers={"x-mira-lavoro": lav.id, "retry-after": "30"})


@app.get("/stato")
def stato():
    libera = _libera_gb() if torch.cuda.is_available() else None
    return {**_stato, "vram_libera_gb": round(libera, 1) if libera else None, "in_coda": _coda.qsize()}


@app.post("/lavori")
def nuovo_lavoro(r: Richiesta):
    lav = _accoda(r)
    return _risposta(lav)


@app.get("/lavori/{id}")
def lavoro(id: str):
    lav = _lavori.get(id)
    if not lav:
        # Dopo un riavvio del servizio il video finito è ancora su disco.
        mp4 = _dal_disco(id) if len(id) == 12 and all(c in "0123456789abcdef" for c in id) else None
        if mp4:
            return Response(mp4, media_type="video/mp4", headers={"x-mira-lavoro": id})
        errore = _errore_dal_disco(id) if mp4 is None and len(id) == 12 else None
        if errore:
            return Response(errore, status_code=503)
        return Response(status_code=404)
    return _risposta(lav)


if os.environ.get("VIDEO_SENZA_CONTROLLO") != "1":
    if not scheda_abbastanza_grande():
        raise SystemExit("Scheda troppo piccola per il video: il servizio non parte.")
    threading.Thread(target=_sorvegliante, daemon=True).start()
    _riprendi_coda()
    threading.Thread(target=_esecutore, daemon=True).start()
