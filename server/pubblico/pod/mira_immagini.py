"""
Immagini di Mira con FLUX.1 schnell (licenza Apache 2.0) sul pod condiviso.

Gira in un ambiente separato (/workspace/flux/venv) e ascolta solo su 127.0.0.1:8020:
dall'esterno ci si arriva passando dal gateway (aehtra_server.py, /v1/surrexi2/immagini).

Memoria (misurata il 6/12/2026 su A40 da 46 GB, con Qwen4 di Mira fisso a 21,8 GB):
- i pesi si caricano in RAM alla prima richiesta e ci restano; in VRAM vanno solo quando serve un'immagine;
- il transformer è in fp8 (circa 12 GB) e viene calcolato in bf16 strato per strato;
- T5 è anche lui in fp8 (circa 5 GB): sale in VRAM solo per leggere il testo, poi torna in RAM;
- dopo SCARICA_DOPO secondi senza richieste (5 minuti) anche il transformer torna in RAM.
Se la VRAM libera non basta (per esempio Allusive sta usando la GPU) l'immagine resta in coda e
parte appena c'è posto: FLUX non toglie mai memoria a Mira o ad Allusive.

CPU: il container ha una quota di circa 7,6 core e Mira (llama-server) ne usa 6. Per non
rallentarla il servizio gira con priorità minima (nice 19) e al massimo FLUX_CORE core (2).

  POST /genera {"prompt": "...", "larghezza": 1024, "altezza": 1024, "passi": 4, "seme": 123}
       -> image/jpeg (intestazioni x-mira-ms, x-mira-seme)
       -> se dopo 150 s la GPU è ancora occupata: 202 {"lavoro": id} e l'immagine resta in coda
  POST /lavori {...}   -> 202 {"lavoro": id, "davanti": n}   (per i lotti, es. copertine)
  GET  /lavori/{id}    -> image/jpeg quando è pronta, altrimenti 202
  GET  /stato

Per i premi e le skin di Allusive (pannello admin «Studio», 6/12/2026), facoltativi:
  "trasparente": true  -> sfondo tolto con rembg (isnet-general-use, MIT/Apache): risposta image/png
  "base": "<png/jpeg base64>", "forza": 0.2-0.95 -> si parte da quell'immagine (img2img, stessi pesi:
       nessuna memoria in più), per esempio un personaggio a cui cambiare i vestiti
"""
import io
import os
import queue
import threading
import time

# Prima di importare torch: limita i thread di calcolo e abbassa la priorità del processo.
CORE = max(1, int(os.environ.get("FLUX_CORE", "2")))
for _v in ("OMP_NUM_THREADS", "MKL_NUM_THREADS", "OPENBLAS_NUM_THREADS"):
    os.environ[_v] = str(CORE)
try:
    os.nice(19 - os.nice(0))
except OSError:
    pass
try:
    _cpu = sorted(os.sched_getaffinity(0))
    os.sched_setaffinity(0, _cpu[-CORE:])
except (AttributeError, OSError):
    pass

import torch

torch.set_num_threads(CORE)
torch.set_num_interop_threads(1)
from fastapi import FastAPI, Response
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

BASE = os.environ.get("FLUX_BASE", "/workspace/flux/modelli/schnell")
TRANSFORMER = os.environ.get("FLUX_TRANSFORMER", "/workspace/flux/modelli/kijai/flux1-schnell-fp8-e4m3fn.safetensors")
SCARICA_DOPO = int(os.environ.get("FLUX_SCARICA_DOPO", "300"))
# Margine che deve restare libero in VRAM dopo aver caricato un pezzo del modello.
# Con il transformer in fp8 (12 GB) servono circa 14 GB liberi per caricarlo.
MARGINE_GB = float(os.environ.get("FLUX_MARGINE_GB", "2"))
ATTESA_SINCRONA = float(os.environ.get("FLUX_ATTESA", "150"))
ATTESA_PASSO = float(os.environ.get("FLUX_ATTESA_PASSO", "5"))
GB = 1024 ** 3
FP8 = torch.float8_e4m3fn
BF16 = torch.bfloat16

app = FastAPI()
_blocco = threading.Lock()
_stato = {"caricato_ram": False, "in_attesa_gpu": False, "transformer_gpu": False, "ultimo_uso": 0.0, "immagini": 0, "errore": None}
_m = {}


def _gb(modulo):
    return sum(p.numel() * p.element_size() for p in modulo.parameters()) / GB


def _libera_gb():
    libera, _ = torch.cuda.mem_get_info()
    return libera / GB


def _carica_ram():
    """Una volta sola: tutto in RAM, pesi grandi in fp8."""
    if _stato["caricato_ram"]:
        return
    from diffusers import FluxPipeline, FluxTransformer2DModel
    from diffusers.hooks import apply_layerwise_casting
    t0 = time.time()
    transformer = FluxTransformer2DModel.from_single_file(
        TRANSFORMER, config=BASE, subfolder="transformer", torch_dtype=BF16)
    # enable_layerwise_casting() di FluxTransformer2DModel lascia sempre in bf16 tutto ciò che si chiama
    # «norm», compresi i grandi Linear di modulazione (norm1.linear): 2,2 GB in più. Il file è già tutto
    # in fp8, quindi tenerli in fp8 non perde precisione. Restano in bf16 solo ingressi e uscita.
    apply_layerwise_casting(transformer, storage_dtype=FP8, compute_dtype=BF16,
                            skip_modules_pattern=["^x_embedder$", "^context_embedder$", "time_text_embed", "^proj_out$"])
    testo = FluxPipeline.from_pretrained(BASE, transformer=None, vae=None, torch_dtype=BF16)
    # T5-XXL in fp8 solo per i Linear: da 9,5 a circa 5 GB. «wo» resta com'è perché T5
    # controlla il suo dtype prima di chiamarlo (e lo tiene apposta a precisione più alta).
    apply_layerwise_casting(testo.text_encoder_2, storage_dtype=FP8, compute_dtype=BF16,
                            skip_modules_pattern=["norm", "shared", "embed", r"DenseReluDense\.wo$"])
    immagine = FluxPipeline.from_pretrained(
        BASE, transformer=transformer, text_encoder=None, text_encoder_2=None,
        tokenizer=None, tokenizer_2=None, torch_dtype=BF16)
    # Decodifica a riquadri: a 1024×1024 evita un picco di circa 3 GB.
    immagine.vae.enable_tiling()
    _m.update(testo=testo, immagine=immagine)
    _stato["caricato_ram"] = True
    print(f"FLUX in RAM in {time.time() - t0:.1f}s: transformer {_gb(transformer):.1f} GB, "
          f"T5 {_gb(testo.text_encoder_2):.1f} GB", flush=True)


def _transformer_su_gpu():
    if _stato["transformer_gpu"]:
        return True
    p = _m["immagine"]
    serve = _gb(p.transformer) + _gb(p.vae) + MARGINE_GB
    if _libera_gb() < serve:
        return False
    p.to("cuda")
    _stato["transformer_gpu"] = True
    return True


def _scarica_gpu():
    if _stato["transformer_gpu"]:
        _m["immagine"].to("cpu")
        _stato["transformer_gpu"] = False
    torch.cuda.empty_cache()


def _testo_in_embedding(prompt):
    t = _m["testo"]
    serve = _gb(t.text_encoder_2) + _gb(t.text_encoder) + 1.0
    sulla_gpu = _libera_gb() >= serve
    if not sulla_gpu and _stato["transformer_gpu"]:
        # Meglio spostare un attimo il transformer che leggere il testo sulla CPU.
        _scarica_gpu()
        sulla_gpu = _libera_gb() >= serve
    if not sulla_gpu:
        return None
    t.to("cuda")
    try:
        with torch.inference_mode():
            emb, pooled, _ = t.encode_prompt(prompt=prompt, prompt_2=None, device="cuda",
                                             max_sequence_length=256)
    finally:
        t.to("cpu")
        torch.cuda.empty_cache()
    return emb, pooled


def _sorvegliante():
    while True:
        time.sleep(15)
        # Anche a riposo: se un video aspetta la nostra memoria, FLUX esce subito (senza aspettare 5 minuti).
        if _stato["transformer_gpu"] and _blocco.acquire(blocking=False):
            try:
                _cedi_al_video()
            finally:
                _blocco.release()
        if _stato["transformer_gpu"] and time.time() - _stato["ultimo_uso"] > SCARICA_DOPO:
            with _blocco:
                if time.time() - _stato["ultimo_uso"] > SCARICA_DOPO:
                    _scarica_gpu()
                    print("FLUX scaricato dalla VRAM dopo inattività", flush=True)


threading.Thread(target=_sorvegliante, daemon=True).start()


class Richiesta(BaseModel):
    prompt: str = Field(min_length=1, max_length=1500)
    larghezza: int = Field(1024, ge=256, le=1536)
    altezza: int = Field(1024, ge=256, le=1536)
    passi: int = Field(4, ge=1, le=8)
    seme: int | None = None
    qualita: int = Field(90, ge=50, le=100)
    trasparente: bool = False
    base: str | None = Field(None, max_length=3_000_000)
    forza: float = Field(0.55, ge=0.2, le=0.95)


@app.get("/stato")
def stato():
    libera = _libera_gb() if torch.cuda.is_available() else None
    return {**_stato, "vram_libera_gb": round(libera, 1) if libera else None, "scarica_dopo_s": SCARICA_DOPO}


# 7/12/2026: un'immagine chiesta non deve perdersi. La richiesta si scrive su disco finché non è finita
# (CODA/<id>.json) e rientra in coda se il servizio riparte; il risultato resta in USCITE/<id>.jpg|png
# (gli ultimi TIENI_FILE) e si ritrova anche dopo un riavvio o quando è uscito dalla memoria.
CODA = os.environ.get("FLUX_CODA", "/workspace/flux/coda")
USCITE = os.environ.get("FLUX_USCITE", "/workspace/flux/uscite")
TIENI_FILE = int(os.environ.get("FLUX_TIENI_FILE", "300"))


def _id_valido(id):
    return len(id) == 12 and all(c in "0123456789abcdef" for c in id)


def _scrivi_richiesta(lav):
    try:
        import json
        os.makedirs(CODA, exist_ok=True)
        tmp = os.path.join(CODA, lav.id + ".json.tmp")
        with open(tmp, "w") as f:
            json.dump({"id": lav.id, "creato": lav.creato, "r": lav.r.model_dump()}, f)
        os.replace(tmp, os.path.join(CODA, lav.id + ".json"))
    except (OSError, TypeError, ValueError) as e:
        print("richiesta immagine non scritta su disco:", e, flush=True)


def _chiudi_richiesta(lav):
    try:
        if lav.stato == "pronto" and lav.jpeg:
            os.makedirs(USCITE, exist_ok=True)
            est = ".png" if lav.jpeg[:4] == b"\x89PNG" else ".jpg"
            with open(os.path.join(USCITE, lav.id + est), "wb") as f:
                f.write(lav.jpeg)
            vecchi = sorted((os.path.join(USCITE, n) for n in os.listdir(USCITE)), key=os.path.getmtime)
            for v in vecchi[:-TIENI_FILE]:
                os.remove(v)
        elif lav.stato == "errore":
            with open(os.path.join(CODA, lav.id + ".errore"), "w") as f:
                f.write(lav.errore or "")
    except OSError as e:
        print("immagine non salvata su disco:", e, flush=True)
    try:
        os.remove(os.path.join(CODA, lav.id + ".json"))
    except OSError:
        pass


def _dal_disco(id):
    for est, tipo in ((".jpg", "image/jpeg"), (".png", "image/png")):
        try:
            with open(os.path.join(USCITE, id + est), "rb") as f:
                return f.read(), tipo
        except OSError:
            continue
    return None


class _Lavoro:
    def __init__(self, r, id=None, creato=None):
        self.id = id or os.urandom(6).hex()
        self.r, self.stato, self.creato = r, "in_coda", creato or time.time()
        self.jpeg = self.errore = None
        self.ms = self.seme = None
        self.fatto = threading.Event()


_coda = queue.Queue()
_lavori = {}  # id -> _Lavoro (gli ultimi TIENI_LAVORI)
TIENI_LAVORI = 50


class _Occupata(Exception):
    pass


_rembg = {}


def _senza_sfondo(img):
    """Toglie lo sfondo (rembg su CPU, con i core e la priorità del servizio). Se rembg manca,
    restituisce None e l'immagine resta com'è (il gioco ha un piano di riserva)."""
    try:
        if "sessione" not in _rembg:
            os.environ.setdefault("U2NET_HOME", "/workspace/flux/modelli/rembg")
            from rembg import new_session
            _rembg["sessione"] = new_session("isnet-general-use")
        from rembg import remove
        return remove(img, session=_rembg["sessione"])
    except Exception as e:  # pacchetto o modello mancante: lo si vede in /stato
        _stato["errore_rembg"] = repr(e)[:300]
        return None


def _immagine_base(r, w, h):
    import base64
    from PIL import Image
    img = Image.open(io.BytesIO(base64.b64decode(r.base)))
    if img.mode in ("RGBA", "LA", "P"):
        fondo = Image.new("RGB", img.size, (11, 10, 28))
        img = img.convert("RGBA")
        fondo.paste(img, mask=img.split()[-1])
        img = fondo
    return img.convert("RGB").resize((w, h), Image.LANCZOS)


def _pipeline_img2img():
    """Stessi componenti già in memoria: nessun peso in più.
    Attenzione: FluxImg2ImgPipeline.from_pipe() converte tutto in float32 (anche il transformer in fp8)
    e porta la RAM a ~48 GB: sulla A100 da 64 GB il 6/12/2026 il kernel ha ucciso il servizio.
    Per questo la pipeline si costruisce a mano con gli stessi oggetti, senza nessuna conversione."""
    if "img2img" not in _m:
        from diffusers import FluxImg2ImgPipeline
        p = _m["immagine"]
        _m["img2img"] = FluxImg2ImgPipeline(
            scheduler=p.scheduler, vae=p.vae, text_encoder=None, tokenizer=None,
            text_encoder_2=None, tokenizer_2=None, transformer=p.transformer)
    return _m["img2img"]


# 7/12/2026: un video chiesto in chat restava fermo ore perché le immagini in serie (Svela, premi, temi)
# tenevano la memoria della scheda. Se il servizio video aspetta memoria e liberandola gliela si darebbe,
# FLUX esce un momento dalla VRAM e l'immagine aspetta: il video entra e le immagini ripartono subito dopo.
VIDEO_STATO = os.environ.get("MIRA_VIDEO_STATO", "http://127.0.0.1:8021/stato")
VIDEO_SERVE_GB = float(os.environ.get("VIDEO_SERVE_GB", "40"))


def _video_in_attesa():
    try:
        import json
        import urllib.request
        with urllib.request.urlopen(VIDEO_STATO, timeout=2) as r:
            v = json.load(r)
        return bool(v.get("in_attesa_gpu")) and not v.get("caricato")
    except (OSError, ValueError, TypeError, AttributeError):
        return False


def _cedi_al_video():
    """True se un video aspetta la memoria e cedendo la nostra la avrebbe: allora FLUX esce dalla VRAM."""
    if not _video_in_attesa():
        return False
    nostra = _gb(_m["immagine"].transformer) + _gb(_m["immagine"].vae) if _stato["transformer_gpu"] else 0.0
    if _libera_gb() + nostra < VIDEO_SERVE_GB:
        return False
    if _stato["transformer_gpu"]:
        _scarica_gpu()
        print("FLUX esce dalla VRAM: c'è un video in attesa", flush=True)
    return True


def _produci(r):
    """Una immagine. Solleva _Occupata se ora la VRAM non basta: chi chiama aspetta e riprova."""
    t0 = time.time()
    _carica_ram()
    _stato["ultimo_uso"] = time.time()
    if _cedi_al_video():
        raise _Occupata()
    emb = _testo_in_embedding(r.prompt)
    if emb is None or not _transformer_su_gpu():
        raise _Occupata()
    seme = r.seme if r.seme is not None else int.from_bytes(os.urandom(4), "little")
    w, h = r.larghezza // 16 * 16, r.altezza // 16 * 16
    try:
        with torch.inference_mode():
            if r.base:
                # con forza 0.5 e 4 passi ne restano 2: se ne chiedono di più per avere almeno 3 passi veri
                passi = max(r.passi, int(3 / r.forza + 0.999))
                img = _pipeline_img2img()(
                    image=_immagine_base(r, w, h), strength=r.forza,
                    prompt_embeds=emb[0], pooled_prompt_embeds=emb[1], width=w, height=h,
                    num_inference_steps=passi, guidance_scale=0.0, max_sequence_length=256,
                    generator=torch.Generator("cuda").manual_seed(seme),
                ).images[0]
            else:
                img = _m["immagine"](
                    prompt_embeds=emb[0], pooled_prompt_embeds=emb[1], width=w, height=h,
                    num_inference_steps=r.passi, guidance_scale=0.0, max_sequence_length=256,
                    generator=torch.Generator("cuda").manual_seed(seme),
                ).images[0]
    except torch.cuda.OutOfMemoryError:
        _scarica_gpu()
        raise _Occupata()
    picco = torch.cuda.max_memory_allocated() / GB
    torch.cuda.reset_peak_memory_stats()
    torch.cuda.empty_cache()
    print(f"immagine {w}x{h} in {time.time() - t0:.1f}s, picco VRAM {picco:.1f} GB", flush=True)
    buf = io.BytesIO()
    senza = _senza_sfondo(img) if r.trasparente else None
    if senza is not None:
        senza.save(buf, format="PNG", optimize=True)
    else:
        img.save(buf, format="JPEG", quality=r.qualita)
    _stato["ultimo_uso"] = time.time()
    _stato["immagini"] += 1
    return buf.getvalue(), int((time.time() - t0) * 1000), seme


def _esecutore():
    """Gestore della GPU: un lavoro alla volta, in ordine. Se la VRAM libera non basta (Mira e Allusive
    hanno la precedenza) il lavoro resta in coda e si riprova ogni ATTESA_PASSO secondi, senza mai
    forzare: FLUX entra solo quando c'è posto."""
    while True:
        lav = _coda.get()
        lav.stato = "in_corso"
        avvisato = False
        while True:
            with _blocco:
                try:
                    lav.jpeg, lav.ms, lav.seme = _produci(lav.r)
                    lav.stato = "pronto"
                    _chiudi_richiesta(lav)
                    _stato["errore"] = None
                    break
                except _Occupata:
                    _stato["in_attesa_gpu"] = True
                except Exception as e:  # pesi mancanti o libreria diversa: lo si vede in /stato
                    lav.stato, lav.errore = "errore", "Il modello per le immagini non è pronto."
                    _chiudi_richiesta(lav)
                    _stato["errore"] = repr(e)[:500]
                    break
            if not avvisato:
                print(f"lavoro {lav.id} in coda: VRAM libera {_libera_gb():.1f} GB, aspetto", flush=True)
                avvisato = True
            time.sleep(ATTESA_PASSO)
        _stato["in_attesa_gpu"] = False
        lav.fatto.set()


def _precarica():
    # Facoltativo (FLUX_PRECARICA=1): carica in RAM all'avvio. Spento di base, perché il
    # caricamento occupa la CPU per circa 2 minuti; senza, i pesi entrano in RAM alla prima
    # richiesta e poi ci restano.
    if os.environ.get("FLUX_PRECARICA", "0") == "1":
        with _blocco:
            try:
                _carica_ram()
            except Exception as e:
                _stato["errore"] = repr(e)[:500]


def _riprendi_coda():
    """Rimette in coda, in ordine, le immagini rimaste a metà prima di un riavvio."""
    import json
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
            print("richiesta immagine illeggibile:", n, e, flush=True)
    for lav in sorted(voci, key=lambda x: x.creato):
        _lavori[lav.id] = lav
        _coda.put(lav)
    if voci:
        print(f"immagini riprese dopo il riavvio: {len(voci)}", flush=True)


threading.Thread(target=_precarica, daemon=True).start()
if os.environ.get("FLUX_SENZA_CONTROLLO") != "1":
    _riprendi_coda()
threading.Thread(target=_esecutore, daemon=True).start()


def _accoda(r):
    lav = _Lavoro(r)
    _scrivi_richiesta(lav)
    _lavori[lav.id] = lav
    for vecchio in list(_lavori)[:-TIENI_LAVORI]:
        if _lavori[vecchio].fatto.is_set():
            del _lavori[vecchio]
    _coda.put(lav)
    return lav


def _in_coda_prima(lav):
    return sum(1 for x in _lavori.values() if x.stato == "in_coda" and x.creato < lav.creato)


def _risposta(lav):
    if lav.stato == "pronto":
        tipo = "image/png" if lav.jpeg[:4] == b"\x89PNG" else "image/jpeg"
        return Response(lav.jpeg, media_type=tipo,
                        headers={"x-mira-ms": str(lav.ms), "x-mira-seme": str(lav.seme), "x-mira-lavoro": lav.id})
    if lav.stato == "errore":
        return Response(lav.errore, status_code=503)
    # Ancora in coda: il risultato resta disponibile su /lavori/{id}.
    return JSONResponse({"lavoro": lav.id, "stato": lav.stato, "davanti": _in_coda_prima(lav)}, status_code=202,
                        headers={"x-mira-lavoro": lav.id, "retry-after": "20"})


@app.post("/genera")
def genera(r: Richiesta):
    """Aspetta l'immagine fino a ATTESA_SINCRONA secondi; se la GPU è occupata più a lungo risponde 202
    con l'id del lavoro, che resta in coda."""
    lav = _accoda(r)
    lav.fatto.wait(ATTESA_SINCRONA)
    return _risposta(lav)


@app.post("/lavori")
def nuovo_lavoro(r: Richiesta):
    lav = _accoda(r)
    return JSONResponse({"lavoro": lav.id, "stato": lav.stato, "davanti": _in_coda_prima(lav)}, status_code=202)


@app.get("/lavori/{id}")
def lavoro(id: str):
    lav = _lavori.get(id)
    if not lav:
        # Dopo un riavvio, o uscita dalla memoria: il risultato è ancora su disco.
        trovato = _dal_disco(id) if _id_valido(id) else None
        if trovato:
            return Response(trovato[0], media_type=trovato[1], headers={"x-mira-lavoro": id})
        if _id_valido(id):
            try:
                with open(os.path.join(CODA, id + ".errore")) as f:
                    return Response(f.read() or "Non sono riuscita a creare l'immagine.", status_code=503)
            except (OSError, ValueError):
                pass
        return Response(status_code=404)
    return _risposta(lav)
