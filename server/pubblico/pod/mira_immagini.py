"""
Immagini di Mira con FLUX.1 schnell (licenza Apache 2.0) sul pod condiviso.

Gira in un ambiente separato (/workspace/flux/venv) e ascolta solo su 127.0.0.1:8020:
dall'esterno ci si arriva passando dal gateway (aehtra_server.py, /v1/surrexi2/immagini).

Memoria (misurata il 6/12/2026 su A40 da 46 GB, con Qwen4 di Mira fisso a 21,8 GB):
- i pesi restano sempre in RAM; in VRAM vanno solo quando serve un'immagine;
- il transformer è in fp8 (circa 12 GB) e viene calcolato in bf16 strato per strato;
- T5 è anche lui in fp8 (circa 5 GB): sale in VRAM solo per leggere il testo, poi torna in RAM;
- dopo SCARICA_DOPO secondi senza richieste (5 minuti) anche il transformer torna in RAM.
Se la VRAM libera non basta (per esempio Allusive sta usando la GPU) risponde 503 invece di
rischiare di far mancare memoria a Mira.

  POST /genera {"prompt": "...", "larghezza": 1024, "altezza": 1024, "passi": 4, "seme": 123}
       -> image/jpeg (intestazioni x-mira-ms, x-mira-seme)
  GET  /stato
"""
import io
import os
import threading
import time

import torch
from fastapi import FastAPI, Response
from pydantic import BaseModel, Field

BASE = os.environ.get("FLUX_BASE", "/workspace/flux/modelli/schnell")
TRANSFORMER = os.environ.get("FLUX_TRANSFORMER", "/workspace/flux/modelli/kijai/flux1-schnell-fp8-e4m3fn.safetensors")
SCARICA_DOPO = int(os.environ.get("FLUX_SCARICA_DOPO", "300"))
# Margine che deve restare libero in VRAM dopo aver caricato un pezzo del modello.
MARGINE_GB = float(os.environ.get("FLUX_MARGINE_GB", "4"))
GB = 1024 ** 3
FP8 = torch.float8_e4m3fn
BF16 = torch.bfloat16

app = FastAPI()
_blocco = threading.Lock()
_stato = {"caricato_ram": False, "transformer_gpu": False, "ultimo_uso": 0.0, "immagini": 0, "errore": None}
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


@app.get("/stato")
def stato():
    libera = _libera_gb() if torch.cuda.is_available() else None
    return {**_stato, "vram_libera_gb": round(libera, 1) if libera else None, "scarica_dopo_s": SCARICA_DOPO}


@app.post("/genera")
def genera(r: Richiesta):
    if not _blocco.acquire(timeout=120):
        return Response("Sto già disegnando: riprova tra poco.", status_code=503)
    try:
        t0 = time.time()
        try:
            _carica_ram()
        except Exception as e:  # pesi mancanti o libreria diversa: lo si vede in /stato
            _stato["errore"] = repr(e)[:500]
            return Response("Il modello per le immagini non è pronto.", status_code=503)
        _stato["ultimo_uso"] = time.time()
        emb = _testo_in_embedding(r.prompt)
        if emb is None or not _transformer_su_gpu():
            return Response("La GPU è occupata: riprova tra qualche minuto.", status_code=503)
        seme = r.seme if r.seme is not None else int.from_bytes(os.urandom(4), "little")
        w, h = r.larghezza // 16 * 16, r.altezza // 16 * 16
        with torch.inference_mode():
            img = _m["immagine"](
                prompt_embeds=emb[0], pooled_prompt_embeds=emb[1], width=w, height=h,
                num_inference_steps=r.passi, guidance_scale=0.0, max_sequence_length=256,
                generator=torch.Generator("cuda").manual_seed(seme),
            ).images[0]
        picco = torch.cuda.max_memory_allocated() / GB
        torch.cuda.reset_peak_memory_stats()
        torch.cuda.empty_cache()
        print(f"immagine {w}x{h} in {time.time() - t0:.1f}s, picco VRAM {picco:.1f} GB", flush=True)
        buf = io.BytesIO()
        img.save(buf, format="JPEG", quality=r.qualita)
        _stato["ultimo_uso"] = time.time()
        _stato["immagini"] += 1
        _stato["errore"] = None
        ms = int((time.time() - t0) * 1000)
        return Response(buf.getvalue(), media_type="image/jpeg",
                        headers={"x-mira-ms": str(ms), "x-mira-seme": str(seme)})
    except torch.cuda.OutOfMemoryError:
        _scarica_gpu()
        return Response("La GPU è occupata: riprova tra qualche minuto.", status_code=503)
    finally:
        _blocco.release()
