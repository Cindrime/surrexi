"""
La voce di Surrexi (30/11/2026): sintesi vocale con Qwen3-TTS, in un ambiente
Python separato (/workspace/aehtra/venv-voce), perché il pacchetto qwen-tts
richiede transformers==4.57.3, troppo vecchio per il modello di Surrexi
(Qwen3.5). Gira solo in locale sul pod (127.0.0.1:8765; la 8001 è già usata
da un servizio dell'immagine RunPod); il server di Surrexi
(aehtra_server.py) le passa le richieste da /v1/audio/speech.

La voce è sempre la stessa su tutti i pod:
1. la descrizione della voce si sceglie dal pannello admin (Personalità) ed è
   letta da /api/aehtra/personalita, con un numero di versione;
2. se un altro pod ha già creato il campione di quella versione lo si scarica
   dal sito, altrimenti lo si "disegna" con VoiceDesign e lo si carica sul sito;
3. poi il modello Base la clona per ogni frase (design-then-clone, il metodo
   consigliato dagli autori per una voce di personaggio costante). Se la voce
   viene cambiata dal pannello, entro 2 minuti si passa a quella nuova.

Espone: POST /parla {testo}  -> audio WAV
        GET  /stato          -> pronta / errore / modello
        GET  /riferimento.wav e /riferimento.txt
"""
import io
import os
import re
import threading
import time
import urllib.request

# L'immagine RunPod imposta HF_HUB_ENABLE_HF_TRANSFER=1: se nell'ambiente
# della voce manca il pacchetto hf_transfer, i download fallirebbero.
try:
    import hf_transfer  # noqa: F401
except ImportError:
    os.environ["HF_HUB_ENABLE_HF_TRANSFER"] = "0"

import numpy as np
import soundfile as sf
import torch
from fastapi import FastAPI, Response
from fastapi.responses import StreamingResponse
from pydantic import BaseModel

SERVER = os.environ.get("AFFINITY_URL", "https://aehtra.giveme1m.it")
CARTELLA = os.environ.get("AEHTRA_DIR", "/workspace/aehtra") + "/voce"
RIF_WAV = CARTELLA + "/riferimento.wav"
RIF_TXT = CARTELLA + "/riferimento.txt"
LINGUA = "Italian"

DESCRIZIONE_VOCE = (
    "Voce femminile giovane e calda, italiana senza accento straniero, chiara e naturale. "
    "Tono gentile, curioso e un po' giocoso, con un filo di mistero. "
    "Ritmo fluido e scorrevole, pronuncia nitida, nessuna esitazione."
)
TESTO_RIFERIMENTO = (
    "Ciao, sono Surrexi. Mi piace scoprire i legami nascosti tra le parole: "
    "a volte sono evidenti, altre volte bisogna cercarli con un po' di fantasia. "
    "Allora, da dove vuoi cominciare?"
)

app = FastAPI()
_stato = {"pronta": False, "errore": None, "modello": None, "origineVoce": None, "versioneVoce": None}
_blocco = threading.Lock()
_modello = None
_prompt = None
_veloce = False  # True se si usa faster-qwen3-tts (grafi CUDA, ~5 volte piu' rapido)


def _classe_modello():
    """faster-qwen3-tts se installato (1/12/2026: la voce normale generava piu'
    lenta del tempo reale, 11 s per 7 s di parlato su A5000), altrimenti qwen-tts."""
    global _veloce
    try:
        from faster_qwen3_tts import FasterQwen3TTS
        _veloce = True
        return lambda nome: FasterQwen3TTS.from_pretrained(nome, device="cuda", dtype=torch.bfloat16)
    except Exception as e:
        _log("faster-qwen3-tts non disponibile, uso qwen-tts:", e)
        from qwen_tts import Qwen3TTSModel
        _veloce = False
        return lambda nome: Qwen3TTSModel.from_pretrained(nome, device_map="cuda:0", dtype=torch.bfloat16, attn_implementation="sdpa")


def _log(*a):
    print(time.strftime("%H:%M:%S"), "[voce]", *a, flush=True)


TOKEN = os.environ.get("AFFINITY_TOKEN", "")
UA = {"user-agent": "Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0"}


def _apri(url, timeout, dati=None, tipo=None):
    """urlopen con lo user-agent degli script del pod: Cloudflare blocca (403)
    quello di default di urllib."""
    h = dict(UA)
    if tipo:
        h["content-type"] = tipo
    rq = urllib.request.Request(url, data=dati, headers=h, method="POST" if dati is not None else "GET")
    return urllib.request.urlopen(rq, timeout=timeout)


def _personalita():
    """Descrizione della voce scelta dal pannello admin (sezione Personalità)."""
    try:
        import json
        j = json.loads(_apri(SERVER + "/api/aehtra/personalita", 15).read())
        return (j.get("voce") or "").strip() or DESCRIZIONE_VOCE, int(j.get("versioneVoce") or 1)
    except Exception as e:
        _log("Personalità non letta, uso quella di base:", e)
        return DESCRIZIONE_VOCE, 0


def _cartella(versione):
    return f"{CARTELLA}/v{versione}"


def _prendi_dal_sito(versione):
    """Campione già creato da un altro pod per questa versione della voce."""
    if versione <= 0:
        return False
    try:
        import base64, json
        j = json.loads(_apri(f"{SERVER}/api/aehtra/voce-campione?v={versione}", 30).read())
        wav = base64.b64decode(j["wav"])
        if len(wav) < 10000 or not j.get("testo"):
            return False
        os.makedirs(_cartella(versione), exist_ok=True)
        with open(_cartella(versione) + "/riferimento.wav", "wb") as f:
            f.write(wav)
        with open(_cartella(versione) + "/riferimento.txt", "w", encoding="utf-8") as f:
            f.write(j["testo"])
        return True
    except Exception as e:
        _log(f"Nessun campione sul sito per la versione {versione}:", e)
        return False


def _manda_al_sito(versione):
    if versione <= 0 or not TOKEN:
        return
    try:
        import base64, json, urllib.parse
        with open(_cartella(versione) + "/riferimento.wav", "rb") as f:
            wav = base64.b64encode(f.read()).decode()
        with open(_cartella(versione) + "/riferimento.txt", encoding="utf-8") as f:
            testo = f.read()
        corpo = json.dumps({"wav": wav, "testo": testo}).encode()
        url = f"{SERVER}/api/aehtra/voce-campione?v={versione}&k={urllib.parse.quote(TOKEN)}"
        _apri(url, 60, dati=corpo, tipo="application/json").read()
        _log(f"Campione della voce v{versione} salvato sul sito.")
    except Exception as e:
        _log("Campione non salvato sul sito:", e)


def _disegna(versione, descrizione):
    """Crea la voce da una descrizione con VoiceDesign (una volta per versione)."""
    _log(f"Disegno la voce v{versione}: {descrizione}")
    m = _classe_modello()("Qwen/Qwen3-TTS-12Hz-1.7B-VoiceDesign")
    try:
        wavs, sr = m.generate_voice_design(text=TESTO_RIFERIMENTO, language=LINGUA, instruct=descrizione)
    finally:
        del m
        torch.cuda.empty_cache()
    os.makedirs(_cartella(versione), exist_ok=True)
    sf.write(_cartella(versione) + "/riferimento.wav", wavs[0], sr)
    with open(_cartella(versione) + "/riferimento.txt", "w", encoding="utf-8") as f:
        f.write(TESTO_RIFERIMENTO)


def _prepara_voce(versione, descrizione):
    """Mette a punto il riferimento per questa versione e crea il prompt di clonazione."""
    global _prompt
    d = _cartella(versione)
    if os.path.isfile(d + "/riferimento.wav") and os.path.isfile(d + "/riferimento.txt"):
        origine = "pod"
    elif _prendi_dal_sito(versione):
        origine = "sito"
    else:
        _disegna(versione, descrizione)
        _manda_al_sito(versione)
        origine = "disegnata ora"
    with open(d + "/riferimento.txt", encoding="utf-8") as f:
        testo_rif = f.read().strip()
    if _veloce:
        # faster-qwen3-tts prepara e tiene in cache il riferimento da solo.
        nuovo = {"ref_audio": d + "/riferimento.wav", "ref_text": testo_rif}
    else:
        nuovo = {"voice_clone_prompt": _modello.create_voice_clone_prompt(ref_audio=d + "/riferimento.wav", ref_text=testo_rif, x_vector_only_mode=False)}
    with _blocco:
        _prompt = nuovo
    global RIF_WAV, RIF_TXT
    RIF_WAV, RIF_TXT = d + "/riferimento.wav", d + "/riferimento.txt"
    _stato.update(origineVoce=origine, versioneVoce=versione, descrizione=descrizione)


def _aspetta_aehtra():
    """La voce parte solo quando il modello di Surrexi è già caricato: così
    misura la memoria GPU davvero libera e non gliela ruba (pod da 16 GB)."""
    for _ in range(240):  # fino a 40 minuti
        try:
            import json
            j = json.loads(urllib.request.urlopen("http://127.0.0.1:8000/salute", timeout=5).read())
            if j.get("pronto"):
                return
        except Exception:
            pass
        time.sleep(10)


def _carica():
    global _modello
    try:
        _aspetta_aehtra()
        carica = _classe_modello()

        descrizione, versione = _personalita()
        # Se la voce va disegnata, VoiceDesign si carica e si scarica prima del
        # modello Base, così non stanno mai in memoria tutti e due insieme.
        if not os.path.isfile(_cartella(versione) + "/riferimento.wav") and not _prendi_dal_sito(versione):
            _disegna(versione, descrizione)
            _manda_al_sito(versione)
        libera_gb = torch.cuda.mem_get_info()[0] / (1024 ** 3)
        # 1.7B occupa ~4 GB: misurato il 30/11/2026 insieme a vLLM al 70% su A4500 da 20 GB.
        nome = "Qwen/Qwen3-TTS-12Hz-1.7B-Base" if libera_gb > float(os.environ.get("AEHTRA_VOCE_SOGLIA_GB", "5")) else "Qwen/Qwen3-TTS-12Hz-0.6B-Base"
        _log(f"Memoria GPU libera {libera_gb:.1f} GB: carico {nome}")
        _modello = carica(nome)
        _prepara_voce(versione, descrizione)
        # Prima frase di prova: con faster-qwen3-tts cattura i grafi CUDA, cosi'
        # la prima frase vera non paga l'attesa.
        with _blocco:
            _modello.generate_voice_clone(text="Ciao.", language=LINGUA, **_prompt)
        _stato["motore"] = "faster-qwen3-tts" if _veloce else "qwen-tts"
        _stato.update(pronta=True, errore=None, modello=nome)
        _log("Voce pronta.")
        threading.Thread(target=_controlla_cambi, daemon=True).start()
    except Exception as e:
        _stato.update(pronta=False, errore=str(e)[:500])
        _log("Errore:", e)


def _controlla_cambi():
    """Ogni 2 minuti: se dal pannello admin è stata scelta un'altra voce, la si
    prepara e si passa a quella senza riavviare il pod."""
    while True:
        time.sleep(120)
        try:
            descrizione, versione = _personalita()
            if versione and versione != _stato.get("versioneVoce"):
                _log(f"Nuova voce richiesta (v{versione}).")
                _stato["cambio"] = f"preparo la voce v{versione}"
                _prepara_voce(versione, descrizione)
                _stato.pop("cambio", None)
        except Exception as e:
            _stato["cambio"] = "errore nel cambio voce: " + str(e)[:200]
            _log("Cambio voce non riuscito:", e)


class Richiesta(BaseModel):
    testo: str
    lingua: str | None = None  # facoltativa: se manca si riconosce dal testo


# Interprete di Mira (6/12/2026): Qwen3-TTS parla 10 lingue, ma con LINGUA fissa a
# "Italian" una frase inglese usciva con la pronuncia italiana. La lingua si
# riconosce dal testo (alfabeto, poi parole frequenti); nel dubbio resta l'italiano.
LINGUE_TTS = {"Italian", "English", "French", "German", "Spanish", "Portuguese", "Russian", "Chinese", "Japanese", "Korean"}
_PAROLE = {
    "Italian": "il lo la gli le di che non per una sono con del della è ho hai questo quello come anche più ma ci si",
    "English": "the and you is are to of it that this what with have for not your be was we they do can will thank thanks please hello sorry where how good morning",
    "French": "le la les et est vous je que une des pas pour avec ce qui dans sur nous il elle sont bonjour merci",
    "German": "der die das und ist ich nicht sie wir ein eine mit zu auf für den dem es sind haben bitte danke",
    "Spanish": "el la los las y es que de un una por con para no está están usted yo muy gracias hola dónde",
    "Portuguese": "o a os as e é que de um uma por com para não está você eu muito obrigado olá onde fica",
}
_PAROLE = {k: set(v.split()) for k, v in _PAROLE.items()}


def lingua_del_testo(testo):
    if re.search(r"[\uac00-\ud7af\u1100-\u11ff]", testo):
        return "Korean"
    if re.search(r"[\u3040-\u30ff]", testo):
        return "Japanese"
    if re.search(r"[\u4e00-\u9fff]", testo):
        return "Chinese"
    if re.search(r"[\u0400-\u04ff]", testo):
        return "Russian"
    parole = re.findall(r"[a-zà-ÿßœ']+", testo.lower())
    punti = {k: sum(w in v for w in parole) for k, v in _PAROLE.items()}
    # lettere che l'italiano non usa
    punti["German"] += 2 * len(re.findall(r"[äöüß]", testo.lower()))
    punti["Spanish"] += 2 * len(re.findall(r"[ñ¿¡]", testo.lower()))
    punti["Portuguese"] += 2 * len(re.findall(r"[ãõç]", testo.lower()))
    punti["French"] += 2 * len(re.findall(r"[çêâîôûëœ]", testo.lower()))
    migliore = max(punti, key=punti.get)
    if migliore != "Italian" and punti[migliore] >= 2 and punti[migliore] > punti["Italian"]:
        return migliore
    return LINGUA


def _lingua(req):
    return req.lingua if req.lingua in LINGUE_TTS else lingua_del_testo(req.testo)


@app.get("/stato")
def stato():
    return _stato


@app.get("/riferimento.wav")
def riferimento_wav():
    if not os.path.isfile(RIF_WAV):
        return Response(status_code=404)
    with open(RIF_WAV, "rb") as f:
        return Response(f.read(), media_type="audio/wav")


@app.get("/riferimento.txt")
def riferimento_txt():
    if not os.path.isfile(RIF_TXT):
        return Response(status_code=404)
    with open(RIF_TXT, encoding="utf-8") as f:
        return Response(f.read(), media_type="text/plain; charset=utf-8")


@app.post("/parla")
def parla(req: Richiesta):
    if not _stato["pronta"]:
        return Response('{"errore":"La voce si sta ancora caricando."}', status_code=503, media_type="application/json")
    testo = " ".join(req.testo.split())[:600]
    if not testo:
        return Response(status_code=400)
    lingua = _lingua(req)
    with _blocco:  # una frase alla volta sulla GPU
        wavs, sr = _modello.generate_voice_clone(text=testo, language=lingua, **_prompt)
    audio = np.asarray(wavs[0], dtype=np.float32)
    buf = io.BytesIO()
    sf.write(buf, audio, sr, format="WAV", subtype="PCM_16")
    return Response(buf.getvalue(), media_type="audio/wav")


# Voce a flusso (2/12/2026): invece di un file .wav per frase, l'audio esce a pezzetti
# (PCM 16 bit mono, 24 kHz) mentre il modello lo genera: la prima parola si sente
# dopo qualche decimo di secondo invece di aspettare la frase intera.
CAMPIONI = 24000
PEZZO_FLUSSO = int(os.environ.get("AEHTRA_VOCE_PEZZO", "8"))  # passi del codec per pezzo (~0,67 s di audio)


def _pcm(a):
    a = np.clip(np.asarray(a, dtype=np.float32).reshape(-1), -1.0, 1.0)
    return (a * 32767.0).astype("<i2").tobytes()


@app.post("/parla_flusso")
def parla_flusso(req: Richiesta):
    if not _stato["pronta"]:
        return Response('{"errore":"La voce si sta ancora caricando."}', status_code=503, media_type="application/json")
    testo = " ".join(req.testo.split())[:600]
    if not testo:
        return Response(status_code=400)
    lingua = _lingua(req)

    def pezzi():
        with _blocco:  # una frase alla volta sulla GPU
            if _veloce:
                for audio, sr, _t in _modello.generate_voice_clone_streaming(text=testo, language=lingua, chunk_size=PEZZO_FLUSSO, **_prompt):
                    if sr != CAMPIONI:
                        audio = np.interp(np.linspace(0, len(audio), int(len(audio) * CAMPIONI / sr), endpoint=False), np.arange(len(audio)), np.asarray(audio, dtype=np.float32).reshape(-1))
                    yield _pcm(audio)
            else:
                wavs, sr = _modello.generate_voice_clone(text=testo, language=lingua, **_prompt)
                audio = np.asarray(wavs[0], dtype=np.float32)
                if sr != CAMPIONI:
                    audio = np.interp(np.linspace(0, len(audio), int(len(audio) * CAMPIONI / sr), endpoint=False), np.arange(len(audio)), audio)
                yield _pcm(audio)

    return StreamingResponse(pezzi(), media_type="audio/pcm", headers={"x-campioni": str(CAMPIONI)})


if __name__ == "__main__":
    import uvicorn

    threading.Thread(target=_carica, daemon=True).start()
    uvicorn.run(app, host="127.0.0.1", port=int(os.environ.get("AEHTRA_VOCE_PORTA", "8765")), log_level="warning")
