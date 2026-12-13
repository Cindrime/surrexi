"""
Server di chat compatibile OpenAI per il modello di Surrexi (Qwen3.5-9B + LoRA,
dal 30/11/2026 — prima era Qwen3-8B), pensato per girare sul pod RunPod e
rispondere all'app AFFINITY tramite il proxy /api/aehtra/chat del sito.

Espone: POST /v1/chat/completions  {messages:[...], max_tokens?, temperature?}
         GET  /salute              controllo rapido che il modello sia pronto
"""
import json
import re
import os
# 1/12/2026: transformers scarica dall'hub kernel già compilati (pacchetto «kernels»)
# che chiedono un triton più nuovo di quello di torch: il modello non si caricava
# («cannot import name 'extra' from triton...»). Si usano i kernel locali.
os.environ.setdefault("USE_HUB_KERNELS", "0")
os.environ.setdefault("DISABLE_KERNEL_MAPPING", "1")
import shutil
import time
import threading
import urllib.error
import urllib.request

import torch
from fastapi import FastAPI, Response, Request
from fastapi.responses import StreamingResponse
from typing import Union, List, Optional
from pydantic import BaseModel

# Qwen3.5 è nativamente multimodale: la scheda ufficiale (Hugging Face) usa
# AutoModelForMultimodalLM + AutoProcessor invece di AutoModelForCausalLM +
# AutoTokenizer. Import difensivo: se la libreria transformers installata sul
# pod è troppo vecchia per avere questa classe, NON deve bloccare l'avvio di
# tutto il server (altrimenti Surrexi resterebbe completamente giù) — si torna
# alle classi classiche, e se anche quelle non bastano per questo modello
# l'errore resta comunque contenuto dentro _carica() più sotto, visibile in
# /salute invece di far crashare il processo.
try:
    from transformers import AutoModelForMultimodalLM as _ClasseModello, AutoProcessor as _ClasseProcessore, BitsAndBytesConfig
    MULTIMODALE = True
except ImportError:
    from transformers import AutoModelForCausalLM as _ClasseModello, AutoTokenizer as _ClasseProcessore, BitsAndBytesConfig
    MULTIMODALE = False

MODELLO = os.environ.get("MODELLO", "/workspace/aehtra/aehtra-qwen3.5-9b-merged")
MODELLO_HF_FALLBACK = os.environ.get("MODELLO_HF", "Qwen/Qwen3.5-9B")
# Adattatore LoRA creato da un riaddestramento incrementale (pod/aehtra_addestra.py),
# se presente viene applicato sopra il modello di base già caricato.
ADATTATORE = os.environ.get("ADATTATORE", "/workspace/aehtra/adattatore")
# Livello 2 (2/12/2026): secondo adattatore, solo per gli enigmi di AFFINITY. Stesso modello di base
# in memoria (+~110 MB): la chat usa l'adattatore di Surrexi, /enigmi/completions usa questo.
ADATTATORE_AFFINITY = os.environ.get("ADATTATORE_AFFINITY", "/workspace/aehtra/adattatori/affinity")
# Scritto da pod/aehtra_avvio.py dopo ogni tentativo di riaddestramento: lo
# leggiamo qui solo per mostrarlo in /salute, senza dover guardare i log a mano.
STATO_RIADDESTRAMENTO = os.environ.get("AEHTRA_DIR", "/workspace/aehtra") + "/stato_riaddestramento.json"
SYSTEM_PROMPT = (
    "Sei Surrexi, l'intelligenza artificiale e regista di AFFINITY, creata da Andrei, un gioco di associazioni di parole. "
    "NOVA, ATLAS, LOKI, NYX ed ECHO sono personaggi del gioco che tu fai parlare quando serve: non sei nessuno di loro, "
    "il tuo nome resta sempre e solo Surrexi. Rispondi sempre in italiano, con frasi chiare e naturali, gentile e un po' giocosa."
)

app = FastAPI()
if os.environ.get("SURREXI_THUNDER_PATH"):
    @app.middleware("http")
    async def ingresso_thunder(req: Request, call_next):
        path = req.scope["path"]
        accesso = "/" + os.environ["SURREXI_THUNDER_PATH"]
        if path.startswith(accesso + "/"):
            path = path[len(accesso):]
            if path not in {"/salute", "/v1/chat/completions", "/v1/audio/speech", "/v1/audio/speech/flusso",
                            "/voce/riferimento.wav", "/voce/riferimento.txt", "/enigmi/completions"}:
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
        # Ognuno dei due modelli può mancare se all'acquisto se n'è scelto uno solo.
        qwen4 = False
        try:
            with urllib.request.urlopen("http://127.0.0.1:8086/v1/models", timeout=3) as r:
                modelli = json.load(r).get("data", [])
            qwen4 = any(m.get("id") == "Qwen4-35B-A3B" for m in modelli)
        except (OSError, ValueError):
            pass
        surrexi = bool(_stato["pronto"])
        if surrexi or qwen4:
            return {"surrexi": surrexi, "qwen4": qwen4}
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

_stato = {"pronto": False, "errore": None, "tok": None, "model": None}


def _carica():
    try:
        origine = MODELLO if os.path.isdir(MODELLO) else MODELLO_HF_FALLBACK
        print("Carico il modello da:", origine, flush=True)
        bnb = BitsAndBytesConfig(
            load_in_4bit=True,
            bnb_4bit_quant_type="nf4",
            bnb_4bit_compute_dtype=torch.bfloat16,
            bnb_4bit_use_double_quant=True,
        )
        tok = _ClasseProcessore.from_pretrained(origine)
        model = _ClasseModello.from_pretrained(
            origine, quantization_config=bnb, device_map="auto", torch_dtype=torch.bfloat16
        )
        if os.path.exists(ADATTATORE + "/adapter_config.json"):
            from peft import PeftModel
            print("Applico l'adattatore riaddestrato:", ADATTATORE, flush=True)
            model = PeftModel.from_pretrained(model, ADATTATORE)
            if os.path.exists(ADATTATORE_AFFINITY + "/adapter_config.json"):
                try:
                    print("Carico anche l'adattatore di AFFINITY:", ADATTATORE_AFFINITY, flush=True)
                    model.load_adapter(ADATTATORE_AFFINITY, adapter_name="affinity")
                    model.set_adapter("default")  # la chat resta sempre su quello di Surrexi
                    _stato["adattatori"] = ["default", "affinity"]
                except Exception as e:  # senza il secondo, gli enigmi usano quello di Surrexi come prima
                    print("Adattatore di AFFINITY non caricato:", e, flush=True)
        model.eval()
        _stato["tok"] = tok
        _stato["model"] = model
        _stato["pronto"] = True
        print("Modello pronto.", flush=True)
    except Exception as e:  # il server resta vivo anche se il caricamento fallisce
        _stato["errore"] = str(e)
        print("Errore nel caricamento del modello:", e, flush=True)


# --- Motore veloce: vLLM (30/11/2026) ----------------------------------------
# Con transformers in 4-bit (bitsandbytes) Surrexi scrive lenta. Se sul pod c'è
# l'ambiente di vLLM (/workspace/aehtra/venv-vllm, installato in sottofondo da
# avvio.sh), si avvia vLLM con una versione del modello già compressa per lui
# (INT4 W4A16) e questo server gli passa le domande. Se vLLM non parte entro il
# tempo limite, si torna al motore di prima (transformers), così Surrexi non resta
# mai senza modello. AEHTRA_MOTORE=transformers forza il motore di prima.
VLLM_PY = os.environ.get("AEHTRA_VLLM_PY", "/workspace/aehtra/venv-vllm/bin/python")
VLLM_MODELLO = os.environ.get("AEHTRA_VLLM_MODELLO", "RedHatAI/Qwen3.5-9B-quantized.w4a16")
VLLM_PORTA = int(os.environ.get("AEHTRA_VLLM_PORTA", "8100"))
VLLM_URL = f"http://127.0.0.1:{VLLM_PORTA}"


def _avvia_vllm():
    """Prova ad avviare vLLM; True se risponde entro il tempo limite."""
    import subprocess

    # 01/12/2026, scelta di Andrei: si torna al modello originale Qwen/Qwen3.5-9B
    # con l'adattatore addestrato (motore transformers). vLLM resta installato ma
    # parte solo con AEHTRA_MOTORE=vllm: oggi non carica l'adattatore.
    if os.environ.get("AEHTRA_MOTORE", "transformers") != "vllm" or not os.path.exists(VLLM_PY):
        return False
    quota = os.environ.get("AEHTRA_VLLM_MEMORIA", "0.7")  # il resto della GPU resta alla voce (il modello da solo occupa ~9,4 GB)
    cmd = [
        VLLM_PY, "-m", "vllm.entrypoints.openai.api_server",
        "--model", VLLM_MODELLO, "--served-model-name", "surrexi", "aehtra",
        "--host", "127.0.0.1", "--port", str(VLLM_PORTA),
        "--gpu-memory-utilization", quota, "--max-model-len", os.environ.get("AEHTRA_VLLM_CONTESTO", "8192"),
        "--limit-mm-per-prompt", '{"image": 0, "video": 0}',
        # Qwen3.5 ha strati "Mamba": ogni conversazione contemporanea vuole un
        # blocco di cache; i 256 predefiniti non ci stanno (errore visto il
        # 30/11/2026 su A4500 da 20 GB). A noi ne bastano pochi.
        "--max-num-seqs", os.environ.get("AEHTRA_VLLM_SEQ", "8"),
    ]
    print("Avvio vLLM:", " ".join(cmd), flush=True)
    log = open(os.environ.get("AEHTRA_DIR", "/workspace/aehtra") + "/vllm.log", "a")
    env = {**os.environ, "HF_HUB_ENABLE_HF_TRANSFER": os.environ.get("HF_HUB_ENABLE_HF_TRANSFER", "0")}
    proc = subprocess.Popen(cmd, stdout=log, stderr=subprocess.STDOUT, env=env)
    _stato["vllm_proc"] = proc
    limite = time.time() + int(os.environ.get("AEHTRA_VLLM_ATTESA", "900"))
    while time.time() < limite:
        if proc.poll() is not None:
            print("vLLM si è chiuso (codice", proc.returncode, "): torno al motore di prima.", flush=True)
            return False
        try:
            with urllib.request.urlopen(VLLM_URL + "/v1/models", timeout=5) as r:
                if r.status == 200:
                    return True
        except Exception:
            pass
        time.sleep(5)
    print("vLLM non è partito in tempo: torno al motore di prima.", flush=True)
    proc.kill()
    return False


def _avvio():
    if os.environ.get("AEHTRA_SENZA_MODELLO") == "1":
        # Macchina comprata solo per Mira: Surrexi non occupa GPU qui.
        _stato.update(disattivata=True, errore="Surrexi non è caricata su questa macchina (solo Mira).")
        print("Surrexi non caricata: macchina solo per Mira.", flush=True)
        return
    try:
        if _avvia_vllm():
            _stato.update(motore="vllm", pronto=True, errore=None)
            print("Surrexi pronta con vLLM.", flush=True)
            return
    except Exception as e:
        print("vLLM non disponibile:", e, flush=True)
    _stato["motore"] = "transformers"
    _carica()


threading.Thread(target=_avvio, daemon=True).start()


class Messaggio(BaseModel):
    role: str
    # Testo semplice oppure (1/12/2026) lista di parti in stile OpenAI:
    # {"type":"text","text":...} e {"type":"image_url","image_url":{"url":"data:image/jpeg;base64,..."}}
    content: Union[str, List[dict]]


class RichiestaChat(BaseModel):
    messages: List[Messaggio]
    max_tokens: Optional[int] = 300
    temperature: Optional[float] = 0.7
    # Streaming (30/11/2026): le parole arrivano man mano (SSE in stile OpenAI),
    # così l'app le mostra subito e la voce parte dalla prima frase pronta.
    stream: Optional[bool] = False


def _dimensione_cartella(percorso):
    """Somma le dimensioni dei file in una cartella (solo stat, niente letture)."""
    totale = 0
    for base, _, file in os.walk(percorso):
        for f in file:
            try:
                totale += os.path.getsize(os.path.join(base, f))
            except OSError:
                pass
    return totale


def _spazio_modello():
    """Spazio occupato dal modello + eventuale adattatore sul pod, in GB
    (idea pannello admin "spazio del modello sul pod": utile prima di un
    riaddestramento). None se non riusciamo a leggerlo."""
    try:
        totale = 0
        origine = MODELLO if os.path.isdir(MODELLO) else None
        if origine:
            totale += _dimensione_cartella(origine)
        else:
            # Pod senza copia locale (30/11/2026): il modello base viene scaricato
            # da Hugging Face nella sua cache, che va contata al suo posto.
            casa = os.environ.get("HF_HOME") or os.path.join(os.path.expanduser("~"), ".cache", "huggingface")
            cache = os.environ.get("HF_HUB_CACHE") or os.path.join(casa, "hub")
            cartella = os.path.join(cache, "models--" + MODELLO_HF_FALLBACK.replace("/", "--"))
            for c in (cartella, os.path.join("/workspace/.cache/huggingface/hub", "models--" + MODELLO_HF_FALLBACK.replace("/", "--"))):
                if os.path.isdir(c):
                    totale += _dimensione_cartella(c)
                    break
        if os.path.isdir(ADATTATORE):
            totale += _dimensione_cartella(ADATTATORE)
        return round(totale / (1024 ** 3), 2) if totale else None
    except Exception:
        return None


def _spazio_disco():
    """Spazio libero/totale su /workspace, in GB."""
    try:
        uso = shutil.disk_usage("/workspace")
        return {"liberoGB": round(uso.free / (1024 ** 3), 1), "totaleGB": round(uso.total / (1024 ** 3), 1)}
    except Exception:
        return None


@app.get("/salute")
def salute():
    risposta = {"pronto": _stato["pronto"], "errore": _stato["errore"], "motore": _stato.get("motore"),
                "disattivata": bool(_stato.get("disattivata"))}
    try:
        with open(STATO_RIADDESTRAMENTO) as f:
            risposta["ultimo_riaddestramento"] = json.load(f)
    except Exception:
        pass
    risposta["spazioModelloGB"] = _spazio_modello()
    risposta["spazioDisco"] = _spazio_disco()
    risposta["voce"] = _stato_voce()
    risposta["strade"] = {**_strade, "chat_attive": _chat_attive[0]}
    risposta["adattatori"] = _stato.get("adattatori") or (["default"] if _stato.get("model") is not None else [])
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


def _chat_vllm(msgs, req):
    """Passa la domanda a vLLM (API compatibile OpenAI): stesso formato di
    risposta, sia intera sia in streaming."""
    corpo = json.dumps({
        "model": "surrexi",
        "messages": msgs,
        "max_tokens": min(int(req.max_tokens or 300), int(os.environ.get("MAX_TOKENS", "8000"))),
        "temperature": max(req.temperature or 0.7, 0.0),
        "stream": bool(req.stream),
        "chat_template_kwargs": {"enable_thinking": False},
    }).encode("utf-8")
    rq = urllib.request.Request(VLLM_URL + "/v1/chat/completions", data=corpo, headers={"content-type": "application/json"}, method="POST")
    if req.stream:
        def pezzi():
            try:
                with urllib.request.urlopen(rq, timeout=300) as r:
                    for riga in r:
                        riga = riga.decode("utf-8").strip()
                        if not riga.startswith("data:"):
                            continue
                        dati = riga[5:].strip()
                        if dati == "[DONE]":
                            break
                        try:
                            j = json.loads(dati)
                            c = (j.get("choices") or [{}])[0].get("delta", {}).get("content")
                        except Exception:
                            c = None
                        if c:
                            yield "data: " + json.dumps({"choices": [{"delta": {"content": c}}]}, ensure_ascii=False) + "\n\n"
            except Exception as e:
                yield "data: " + json.dumps({"errore": "vLLM: " + str(e)[:200]}, ensure_ascii=False) + "\n\n"
            yield "data: [DONE]\n\n"
        return StreamingResponse(pezzi(), media_type="text/event-stream")
    with urllib.request.urlopen(rq, timeout=300) as r:
        j = json.loads(r.read())
    testo = ((j.get("choices") or [{}])[0].get("message") or {}).get("content") or ""
    return {"choices": [{"message": {"role": "assistant", "content": testo.strip()}}], "created": int(time.time()), "model": "surrexi"}


def _fine_turno(tok):
    """Id dei segni che chiudono un turno (<|im_end|>, <|endoftext|>…). Se il modello usa una
    generation_config senza <|im_end|>, il testo non si ferma e Surrexi continua a scrivere da sola
    anche i turni dell'utente («user… assistant…»): qui si indicano espliciti."""
    t = getattr(tok, "tokenizer", tok)
    ids = set()
    for s in ("<|im_end|>", "<|endoftext|>", "<|eot_id|>"):
        try:
            i = t.convert_tokens_to_ids(s)
        except Exception:
            continue
        if isinstance(i, int) and i >= 0 and i != getattr(t, "unk_token_id", None):
            ids.add(i)
    if getattr(t, "eos_token_id", None) is not None:
        ids.add(t.eos_token_id)
    return sorted(ids)


_RUOLO_FINTO = re.compile(r"(?:^|\n)\s*(?:user|assistant|system)\s*(?:\n|$)")


def _taglia_turni_finti(testo):
    """Rete di sicurezza: se compare un'etichetta di ruolo («\nuser\n», «\nassistant\n») il testo finisce lì."""
    m = _RUOLO_FINTO.search(testo)
    return testo[: m.start()].rstrip() if m else testo


def _genera_a_pezzi(tok, model, enc, parametri):
    """Genera in un thread e restituisce i pezzi di testo appena pronti, come
    eventi SSE {"choices":[{"delta":{"content": ...}}]} e infine [DONE]."""
    from transformers import TextIteratorStreamer

    tokenizer = getattr(tok, "tokenizer", tok)  # il processore multimodale contiene il tokenizer
    streamer = TextIteratorStreamer(tokenizer, skip_prompt=True, skip_special_tokens=True, timeout=120)

    def lavora():
        with torch.no_grad():
            model.generate(**enc, **parametri, streamer=streamer)

    threading.Thread(target=lavora, daemon=True).start()
    try:
        visto, inviato = "", 0
        for pezzo in streamer:
            if not pezzo:
                continue
            visto += pezzo
            tagliato = _taglia_turni_finti(visto)
            if len(tagliato) < len(visto):  # comparso un turno finto: si manda solo ciò che sta prima e ci si ferma
                resto = tagliato[inviato:]
                if resto:
                    yield "data: " + json.dumps({"choices": [{"delta": {"content": resto}}]}, ensure_ascii=False) + "\n\n"
                break
            # si trattiene l'ultimo pezzetto: potrebbe essere l'inizio di un'etichetta di ruolo
            sicuro = max(inviato, len(visto) - 12)
            if sicuro > inviato:
                yield "data: " + json.dumps({"choices": [{"delta": {"content": visto[inviato:sicuro]}}]}, ensure_ascii=False) + "\n\n"
                inviato = sicuro
        else:
            if len(visto) > inviato:
                yield "data: " + json.dumps({"choices": [{"delta": {"content": visto[inviato:]}}]}, ensure_ascii=False) + "\n\n"
    except Exception as e:
        yield "data: " + json.dumps({"errore": str(e)[:200]}, ensure_ascii=False) + "\n\n"
    yield "data: [DONE]\n\n"


def _solo_testo(c):
    if isinstance(c, str):
        return c
    return "\n".join(str(p.get("text", "")) for p in c if isinstance(p, dict) and p.get("type") == "text")


def _parti(c):
    if isinstance(c, str):
        return [{"type": "text", "text": c}]
    out = []
    for p in c:
        if not isinstance(p, dict):
            continue
        if p.get("type") == "text":
            out.append({"type": "text", "text": str(p.get("text", ""))})
        elif p.get("type") in ("image_url", "image"):
            url = (p.get("image_url") or {}).get("url") if p.get("type") == "image_url" else p.get("url")
            if isinstance(url, str) and url.startswith("data:image/") and "," in url:
                import base64, io
                from PIL import Image
                try:
                    img = Image.open(io.BytesIO(base64.b64decode(url.split(",", 1)[1]))).convert("RGB")
                    img.thumbnail((1024, 1024))
                    out.append({"type": "image", "image": img})
                except Exception:
                    out.append({"type": "text", "text": "[foto non leggibile]"})
    return out or [{"type": "text", "text": ""}]


# --- Due strade, chat ed enigmi (2/12/2026) -----------------------------------
# Stesso modello, ma il server sa chi chiama: la chat (app di Surrexi, gioco)
# arriva da /v1/chat/completions, gli enigmi di AFFINITY dal servizio a parte
# (aehtra_enigmi.py) da /enigmi/completions. Gli enigmi vanno uno alla volta e
# partono solo quando nessuna chat sta generando: la chat passa sempre prima.
_strade = {"chat": 0, "enigmi": 0, "enigmi_attese": 0}
_chat_attive = [0]
_conta = threading.Lock()
_turno_enigmi = threading.Lock()
STATO_ENIGMI = os.environ.get("AEHTRA_DIR", "/workspace/aehtra") + "/enigmi/stato.json"


def _chat_inizia():
    with _conta:
        _chat_attive[0] += 1
        _strade["chat"] += 1


def _chat_finisce():
    with _conta:
        _chat_attive[0] = max(0, _chat_attive[0] - 1)


async def _con_fine(gen):
    # Starlette trasforma già il generatore in uno asincrono: qui va letto con «async for»
    # (2/12/2026: con «yield from» lo streaming della chat si rompeva e l'app restava su «sta pensando»).
    try:
        async for pezzo in gen:
            yield pezzo
    finally:
        _chat_finisce()


@app.post("/v1/chat/completions")
def chat(req: RichiestaChat):
    _chat_inizia()
    try:
        r = _rispondi(req)
    except BaseException:
        _chat_finisce()
        raise
    if isinstance(r, StreamingResponse):
        r.body_iterator = _con_fine(r.body_iterator)  # la chat resta «attiva» finché lo streaming non finisce
        return r
    _chat_finisce()
    return r


@app.post("/enigmi/completions")
def enigmi(req: RichiestaChat):
    req.stream = False
    with _turno_enigmi:  # un enigma alla volta
        attesa = time.time()
        if _chat_attive[0] > 0:
            with _conta:
                _strade["enigmi_attese"] += 1
        while _chat_attive[0] > 0 and time.time() - attesa < 300:
            time.sleep(0.5)
        with _conta:
            _strade["enigmi"] += 1
        return _rispondi(req, adattatore="affinity")


@app.get("/enigmi/stato")
def enigmi_stato():
    try:
        with open(STATO_ENIGMI) as f:
            stato = json.load(f)
    except Exception:
        stato = {"attivo": False, "nota": "servizio enigmi non ancora partito"}
    return {**stato, "richieste": _strade["enigmi"], "attese_per_chat": _strade["enigmi_attese"]}


def _sistema_in_testa(msgs):
    """3/12/2026 (visto su Thunder): il template di Qwen3.5 più recente rifiuta un messaggio di sistema che
    non sta all'inizio («System message must be at the beginning»). Tutti i messaggi di sistema si uniscono
    in uno solo, in testa; se non ce n'è nessuno si mette quello predefinito."""
    sis = [m for m in msgs if m.get("role") == "system"]
    altri = [m for m in msgs if m.get("role") != "system"]
    if not sis:
        return [{"role": "system", "content": SYSTEM_PROMPT}] + altri
    if len(sis) == 1 and msgs[0].get("role") == "system":
        return msgs
    testo = "\n\n".join(_solo_testo(m.get("content")) for m in sis if _solo_testo(m.get("content")))
    return [{"role": "system", "content": testo}] + altri


def _rispondi(req: RichiestaChat, adattatore=None):
    if not _stato["pronto"]:
        msg = "Il modello si sta ancora caricando, riprova tra poco." if not _stato["errore"] else ("Modello non disponibile: " + _stato["errore"])
        return {"choices": [{"message": {"role": "assistant", "content": msg}}]}
    msgs = [m.dict() for m in req.messages]
    msgs = _sistema_in_testa(msgs)
    if _stato.get("motore") == "vllm":
        return _chat_vllm([{"role": m["role"], "content": _solo_testo(m["content"])} for m in msgs], req)
    tok, model = _stato["tok"], _stato["model"]
    if MULTIMODALE:
        # Il processore multimodale di Qwen3.5 vuole il content come lista di
        # "parti" anche per il solo testo (vedi esempio ufficiale sulla scheda
        # del modello), non come stringa semplice. Le foto (1/12/2026) arrivano
        # come data URL base64 e diventano immagini PIL.
        msgs = [{"role": m["role"], "content": _parti(m["content"])} for m in msgs]
    else:
        msgs = [{"role": m["role"], "content": _solo_testo(m["content"])} for m in msgs]
    try:
        enc = tok.apply_chat_template(msgs, tokenize=True, add_generation_prompt=True, enable_thinking=False, return_tensors="pt", return_dict=True)
    except TypeError:
        # enable_thinking potrebbe non essere supportato dal template di questo modello
        enc = tok.apply_chat_template(msgs, tokenize=True, add_generation_prompt=True, return_tensors="pt", return_dict=True)
    if not hasattr(enc, "items"):
        # Rete di sicurezza: se il processore ignora comunque tokenize=True e
        # restituisce una stringa (visto in produzione il 30/11 con Qwen3.5-9B:
        # AttributeError 'str' object has no attribute 'items'), tokenizziamo
        # a mano invece di far fallire la richiesta con un 500.
        enc = tok(enc, return_tensors="pt")
    enc = {k: v.to(model.device) for k, v in enc.items()}
    parametri = dict(
        max_new_tokens=min(int(req.max_tokens or 300), int(os.environ.get("MAX_TOKENS", "8000"))),
        do_sample=(req.temperature or 0) > 0.01,
        temperature=max(req.temperature or 0.7, 0.01),
        eos_token_id=_fine_turno(tok) or None,
    )
    if req.stream:
        return StreamingResponse(_genera_a_pezzi(tok, model, enc, parametri), media_type="text/event-stream")
    if adattatore and adattatore in (_stato.get("adattatori") or []):
        # adapter_names vale solo per questa generazione: la chat che gira insieme resta su «default»
        parametri["adapter_names"] = [adattatore]
    with torch.no_grad():
        out = model.generate(**enc, **parametri)
    risposta = _taglia_turni_finti(tok.decode(out[0][enc["input_ids"].shape[1]:], skip_special_tokens=True).strip())
    return {
        "choices": [{"message": {"role": "assistant", "content": risposta}}],
        "created": int(time.time()),
        "model": "surrexi",
    }


# 3/12/2026: esami più veloci. Più domande insieme in una sola generazione (riempimento a sinistra, risposta
# greedy). Lo usa solo aehtra_valuta.py, che prima controlla che le risposte siano uguali a quelle una per volta.
class RichiestaLotto(BaseModel):
    richieste: list
    max_tokens: int = 40
    adattatore: str = ""


def _ids_prompt(tok, msgs):
    msgs = _sistema_in_testa(msgs)
    if MULTIMODALE:
        msgs = [{"role": m["role"], "content": _parti(m["content"])} for m in msgs]
    else:
        msgs = [{"role": m["role"], "content": _solo_testo(m["content"])} for m in msgs]
    try:
        enc = tok.apply_chat_template(msgs, tokenize=True, add_generation_prompt=True, enable_thinking=False, return_tensors="pt", return_dict=True)
    except TypeError:
        enc = tok.apply_chat_template(msgs, tokenize=True, add_generation_prompt=True, return_tensors="pt", return_dict=True)
    if not hasattr(enc, "items"):
        enc = tok(enc, return_tensors="pt")
    return enc["input_ids"][0].tolist()


@app.post("/v1/chat/lotto")
def chat_lotto(req: RichiestaLotto):
    if not _stato["pronto"] or _stato.get("motore") == "vllm":
        return Response(status_code=409, content='{"errore":"non disponibile"}', media_type="application/json")
    tok, model = _stato["tok"], _stato["model"]
    testo = getattr(tok, "tokenizer", tok)
    pad = testo.pad_token_id if testo.pad_token_id is not None else testo.eos_token_id
    righe = [_ids_prompt(tok, [dict(m) for m in r.get("messages", [])]) for r in req.richieste]
    lung = max(len(r) for r in righe)
    x = torch.tensor([[pad] * (lung - len(r)) + r for r in righe], device=model.device)
    m = torch.tensor([[0] * (lung - len(r)) + [1] * len(r) for r in righe], device=model.device)
    parametri = dict(max_new_tokens=min(int(req.max_tokens or 40), 1000), do_sample=False,
                     eos_token_id=_fine_turno(tok) or None, pad_token_id=pad)
    if req.adattatore and req.adattatore in (_stato.get("adattatori") or []):
        parametri["adapter_names"] = [req.adattatore] * len(righe)
    with _turno_enigmi, torch.no_grad():
        out = model.generate(input_ids=x, attention_mask=m, **parametri)
    risposte = [_taglia_turni_finti(testo.decode(o[lung:], skip_special_tokens=True).strip()) for o in out]
    return {"risposte": risposte}


# «Addestra adesso» dal pannello admin dell'app (1/12/2026): il server AFFINITY chiama qui con la
# chiave admin; si scarica lotto.sh aggiornato e si addestrano i file approvati (PEZZO=caricati).
# Il lotto gira in una sessione sua, così sopravvive al riavvio di questo server durante l'addestramento.
@app.post("/lotto/avvia")
def lotto_avvia(request: Request):
    import subprocess
    tok = os.environ.get("AFFINITY_TOKEN", "")
    if not tok or request.headers.get("x-token") != tok:
        return Response(status_code=403, content='{"ok":false,"errore":"chiave sbagliata"}', media_type="application/json")
    gira = subprocess.run("pgrep -f 'lotto[^ ]*\\.sh' | head -1", shell=True, capture_output=True, text=True).stdout.strip()
    if gira:
        return {"ok": False, "errore": "C'è già un addestramento in corso."}
    s = os.environ.get("AFFINITY_URL", "https://aehtra.cindrime.eu")
    cmd = (f"cd /workspace/aehtra/script && curl -fsSL {s}/pod/lotto.sh -o lotto_app.sh && "
           # prima la chat (Surrexi), poi gli enigmi (AFFINITY): ognuno solo se ha file approvati
           "PEZZO=caricati EPOCHE=1 BERSAGLIO=aethra bash lotto_app.sh > /workspace/lotto_app.log 2>&1; "
           "PEZZO=caricati EPOCHE=1 BERSAGLIO=affinity bash lotto_app.sh > /workspace/lotto_app_affinity.log 2>&1")
    subprocess.Popen(["bash", "-c", cmd], start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return {"ok": True}


# 2/12/2026: tasto «Salva sul server» nell'app: copia l'adattatore (Surrexi o AFFINITY) sul server
# principale, con l'avanzamento in /workspace/salva_stato.json per la barra di caricamento.
SALVA_STATO = "/workspace/salva_stato.json"


def _token_ok(request):
    tok = os.environ.get("AFFINITY_TOKEN", "")
    return bool(tok) and request.headers.get("x-token") == tok


@app.post("/lotto/salva")
def lotto_salva(request: Request, c: str = "tutti"):
    """Salva sul server principale gli adattatori presenti sul pod, ognuno nel suo posto:
    Surrexi (chat) nel posto principale, AFFINITY nel suo scomparto (c=affinity). c=tutti: entrambi, uno dopo l'altro."""
    import subprocess
    if not _token_ok(request):
        return Response(status_code=403, content='{"ok":false,"errore":"chiave sbagliata"}', media_type="application/json")
    if subprocess.run("pgrep -f 'aehtra_adattatore.py salva'", shell=True, capture_output=True).returncode == 0:
        return {"ok": False, "errore": "C'è già un salvataggio in corso."}
    if subprocess.run("pgrep -f 'lotto[^ ]*\\.sh'", shell=True, capture_output=True).returncode == 0:
        return {"ok": False, "errore": "C'è un addestramento in corso: salva quando ha finito."}
    base = os.environ.get("AEHTRA_DIR", "/workspace/aehtra")
    posti = {"aethra": (base + "/adattatore", ""), "affinity": (base + "/adattatori/affinity", "affinity")}
    scelti = [x for x in (["aethra", "affinity"] if c == "tutti" else [c]) if x in posti and os.path.exists(posti[x][0] + "/adapter_config.json")]
    if not scelti:
        return {"ok": False, "errore": "Sul pod non c'è nessun adattatore da salvare."}

    def scrivi(**k):
        k["quando"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
        with open(SALVA_STATO + ".tmp", "w") as f:
            json.dump(k, f)
        os.replace(SALVA_STATO + ".tmp", SALVA_STATO)

    def lavora():
        nomi = {"aethra": "Surrexi", "affinity": "AFFINITY"}
        esiti, errori = [], []
        for i, x in enumerate(scelti, 1):
            cartella, scomparto = posti[x]
            env = {**os.environ, "ADATTATORE": cartella, "ADATTATORE_C": scomparto, "SALVA_STATO": SALVA_STATO, "SALVA_PARTE": f"{i}/{len(scelti)}"}
            nota = ("AFFINITY " if scomparto else "") + time.strftime("%d/%m %H:%M") + " salvato dall'app"
            with open(base + "/salva.log", "a") as log:
                r = subprocess.run(["python3", "aehtra_adattatore.py", "salva", nota], cwd=base + "/script", env=env, stdout=log, stderr=subprocess.STDOUT)
            try:
                with open(SALVA_STATO) as f:
                    ult = json.load(f)
            except Exception:
                ult = {}
            if r.returncode == 0 and ult.get("versione"):
                esiti.append(f"{nomi[x]}: versione {ult['versione']}")
            else:
                errori.append(f"{nomi[x]}: {ult.get('messaggio') or 'non riuscito'}")
        if errori:
            scrivi(fase="errore", adattatore=c, messaggio=" · ".join(esiti + errori))
        else:
            scrivi(fase="fatto", adattatore=c, fatti=1, totale=1, messaggio="Salvati e ricontrollati — " + " · ".join(esiti))

    scrivi(fase="preparo", fatti=0, totale=0, adattatore=c, parte=1, di=len(scelti), messaggio="Avvio")
    threading.Thread(target=lavora, daemon=True).start()
    return {"ok": True, "adattatori": scelti}


@app.get("/lotto/salva-stato")
def lotto_salva_stato(request: Request):
    if not _token_ok(request):
        return Response(status_code=403, content='{"ok":false}', media_type="application/json")
    try:
        with open(SALVA_STATO) as f:
            return json.load(f)
    except Exception:
        return {"fase": "nessuno"}


@app.post("/lotto/esame")
def lotto_esame(request: Request, c: str = "aethra"):
    import subprocess
    tok = os.environ.get("AFFINITY_TOKEN", "")
    if not tok or request.headers.get("x-token") != tok:
        return Response(status_code=403, content='{"ok":false,"errore":"chiave sbagliata"}', media_type="application/json")
    gira = subprocess.run("pgrep -f 'lotto[^ ]*\\.sh' | head -1", shell=True, capture_output=True, text=True).stdout.strip()
    if gira:
        return {"ok": False, "errore": "C'è già un addestramento in corso."}
    s = os.environ.get("AFFINITY_URL", "https://aehtra.cindrime.eu")
    # 2/12/2026: solo l'esame di Surrexi, senza addestrare né toccare l'adattatore
    cmd = (f"cd /workspace/aehtra/script && curl -fsSL {s}/pod/lotto.sh -o lotto_app.sh && "
           f"PEZZO=esame SOLO_ESAME=1 BERSAGLIO={'affinity' if c == 'affinity' else 'aethra'} bash lotto_app.sh > /workspace/lotto_esame.log 2>&1")
    subprocess.Popen(["bash", "-c", cmd], start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return {"ok": True}
