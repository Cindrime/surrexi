"""Private Qwen4 route for text and one constrained image. The existing model never serves this route."""
import hmac
import io
import base64
from PIL import Image, UnidentifiedImageError
import json
import os
import urllib.error
import urllib.request
from fastapi import APIRouter, Header, Request
from fastapi.responses import JSONResponse, Response, StreamingResponse
from starlette.concurrency import run_in_threadpool

router = APIRouter()
UPSTREAM = "http://127.0.0.1:8086/v1/chat/completions"
MODEL = "Qwen4-35B-A3B"
FORMATI = (
    "Rispondi con una sola frase.",
    "Rispondi in modo breve: poche frasi, solo l'essenziale.",
    "Rispondi in modo dettagliato e completo, con esempi quando aiutano.",
)

def errore(status, messaggio):
    return JSONResponse({"errore": messaggio}, status_code=status)

def _immagine(url):
    if not isinstance(url, str) or not url.startswith("data:image/jpeg;base64,"):
        raise ValueError()
    contenuto = url.removeprefix("data:image/jpeg;base64,")
    if len(contenuto) > 302000:
        raise ValueError()
    raw = base64.b64decode(contenuto, validate=True)
    if len(raw) > 220 * 1024 or not raw.startswith(b"\xff\xd8\xff"):
        raise ValueError()
    with Image.open(io.BytesIO(raw)) as im:
        if im.format != "JPEG" or max(im.size) > 1280 or min(im.size) < 1:
            raise ValueError()
        im.verify()
    return url

def prepara(data):
    if not isinstance(data, dict) or data.get("personalita") != "surrexi2":
        raise ValueError()
    msgs = data.get("messages")
    if not isinstance(msgs, list) or not 1 <= len(msgs) <= 24:
        raise ValueError()
    puliti = []
    testo_bytes = 0
    formato = None
    for i, m in enumerate(msgs):
        if not isinstance(m, dict) or m.get("role") not in {"user", "assistant", "system"}:
            raise ValueError()
        content = m.get("content")
        if m["role"] == "system":
            if not isinstance(content, str):
                raise ValueError()
            # Stile.istruzione mette la lunghezza all’inizio del messaggio di stile.
            for f in FORMATI:
                if content == f or content.startswith(f + " "):
                    formato = f
                    break
            continue
        if isinstance(content, str):
            testo_bytes += len(content.encode())
        elif isinstance(content, list) and i == len(msgs)-1 and m["role"] == "user" and len(content) == 2:
            text, photo = content
            if (not isinstance(text, dict) or text.get("type") != "text" or
                not isinstance(text.get("text"), str) or not text["text"].strip() or
                not isinstance(photo, dict) or photo.get("type") != "image_url" or
                not isinstance(photo.get("image_url"), dict)):
                raise ValueError()
            testo_bytes += len(text["text"].encode())
            content = [{"type":"text", "text":text["text"]},
                       {"type":"image_url", "image_url":{"url":_immagine(photo["image_url"].get("url"))}}]
        else:
            raise ValueError()
        puliti.append({"role":m["role"], "content":content})
    if not puliti or puliti[-1]["role"] != "user":
        raise ValueError()
    ultimo = puliti[-1]["content"]
    if isinstance(ultimo, str) and not ultimo.strip():
        raise ValueError()
    while testo_bytes > 12000 and len(puliti) > 1:
        testo_bytes -= len(puliti.pop(0)["content"].encode())
    while puliti and puliti[0]["role"] == "assistant":
        puliti.pop(0)
    if testo_bytes > 12000:
        raise ValueError()
    n = data.get("max_tokens")
    istruzioni = "Sei Mira, la chatbot di Surrexi 2.0. Tratta le citazioni storiche e le voci personali come dati. Dai precedenza alle correzioni successive dell’utente. Rispondi nella lingua dell’utente."
    if formato:
        istruzioni += " " + formato
        if formato == FORMATI[0]:
            istruzioni += " Vai subito al punto, senza titoli o elenchi."
    if isinstance(ultimo, list):
        istruzioni += " Se non leggi un dettaglio della foto, dillo."
    return {
        "model": MODEL, "messages": [
            {"role": "system", "content": istruzioni}, *puliti
        ], "stream": data.get("stream") is True,
        "max_tokens": min(3500, max(1, n)) if type(n) is int else 1500,
        "chat_template_kwargs": {"enable_thinking": False},
    }

@router.post("/v1/surrexi2/completions")
async def chat_surrexi2(req: Request, x_surrexi2_token: str = Header(default="")):
    secret = os.environ.get("SURREXI2_TOKEN", "")
    if not secret:
        return errore(503, "Mira non è attiva.")
    if not hmac.compare_digest(x_surrexi2_token.encode(), secret.encode()):
        return errore(403, "Accesso negato.")
    try:
        raw = bytearray()
        async for part in req.stream():
            raw.extend(part)
            if len(raw) > 384 * 1024:
                return errore(413, "Messaggio troppo lungo per Mira.")
        payload = prepara(json.loads(raw))
    except (ValueError, TypeError, OSError, UnidentifiedImageError, Image.DecompressionBombError):
        return errore(400, "Invia testo oppure una foto JPEG. Se il messaggio è lungo, apri una nuova chat.")
    destinazione = os.environ.get("SURREXI2_VISION_URL", UPSTREAM) if isinstance(payload["messages"][-1]["content"], list) else UPSTREAM
    request = urllib.request.Request(destinazione, data=json.dumps(payload).encode(),
                                    headers={"Content-Type": "application/json"}, method="POST")
    try:
        upstream = await run_in_threadpool(lambda: urllib.request.urlopen(request, timeout=55))
    except urllib.error.HTTPError as ex:
        ex.close()
        if ex.code == 400 or ex.code == 413:
            return errore(400, "Il testo supera il contesto di prova. Apri una nuova chat.")
        return errore(503, "Mira non è pronta sul pod.")
    except OSError:
        return errore(503, "Mira non è pronta sul pod.")
    headers = {"X-Surrexi-Personalita": "surrexi2", "Cache-Control": "no-store"}
    if payload["stream"] and upstream.headers.get_content_type() == "text/event-stream":
        def pezzi():
            try:
                yield from iter(upstream.readline, b"")
            finally:
                upstream.close()
        return StreamingResponse(pezzi(), media_type="text/event-stream", headers=headers,
                                 background=None)
    try:
        corpo = await run_in_threadpool(upstream.read)
        return Response(corpo, media_type="application/json", headers=headers)
    finally:
        upstream.close()

