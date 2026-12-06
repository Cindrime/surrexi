#!/usr/bin/env python3
"""Svela (Allusive): 10 immagini di prova con FLUX.1 schnell sulla A100, una alla volta.
Prima di ogni immagine aspetta che Mira (llama-server, 127.0.0.1:8086) non stia rispondendo a nessuno:
le immagini si fanno solo quando Mira è libera. Non riavvia nulla e non tocca altri servizi.
Salva in /workspace/flux/prove/svela/<parola>.jpg e stampa le miniature in base64 (per l'anteprima)."""
import base64, io, json, os, sys, time, urllib.request

CARTELLA = "/workspace/flux/prove/svela"
STILE = ("dreamy painterly fantasy illustration, deep indigo and violet night palette with warm golden highlights, "
         "soft cinematic glow, a single clear subject in the center, simple uncluttered background, "
         "storybook concept art, highly detailed, no text, no letters, no watermark")
SOGGETTI = {
    "faro": "a tall striped lighthouse on dark rocks by the sea at night, its beam sweeping across the waves",
    "mongolfiera": "a colorful hot air balloon with a wicker basket floating above soft clouds at dusk",
    "clessidra": "an ornate golden hourglass with glowing sand trickling down, standing on an old wooden table",
    "vulcano": "a volcano erupting glowing orange lava under a starry violet sky, smoke rising",
    "pinguino": "a cute emperor penguin standing on blue ice under the aurora, looking at the viewer",
    "ombrello": "an open red umbrella standing alone in the rain on a cobblestone street at night, lamplight reflections",
    "conchiglia": "a large pearly spiral seashell resting on wet sand at the shoreline, gentle waves, moonlight",
    "bussola": "an antique brass compass with its needle pointing north, lying on an old parchment map",
    "aquilone": "a bright diamond-shaped kite with a long ribbon tail flying high in a windy sky above a beach",
    "girasole": "a single tall sunflower in full bloom facing a golden sunrise in a field",
}

def mira_libera():
    try:
        with urllib.request.urlopen("http://127.0.0.1:8086/slots", timeout=5) as r:
            return not any(isinstance(s, dict) and s.get("is_processing") for s in json.load(r))
    except Exception:
        return True  # se Mira non risponde, non c'è nessuno da rallentare

def aspetta_mira(massimo=900):
    t0 = time.time()
    while not mira_libera() and time.time() - t0 < massimo:
        time.sleep(10)

def genera(parola, seme):
    corpo = json.dumps({"prompt": SOGGETTI[parola] + ", " + STILE, "larghezza": 768, "altezza": 768, "passi": 4, "seme": seme}).encode()
    req = urllib.request.Request("http://127.0.0.1:8020/genera", data=corpo, headers={"content-type": "application/json"})
    with urllib.request.urlopen(req, timeout=400) as r:
        if r.status == 200:
            return r.read()
        lavoro = json.load(r)["lavoro"]
    for _ in range(60):
        time.sleep(20)
        with urllib.request.urlopen(f"http://127.0.0.1:8020/lavori/{lavoro}", timeout=30) as r:
            if r.status == 200:
                return r.read()
    raise RuntimeError("immagine non pronta")

def main():
    os.makedirs(CARTELLA, exist_ok=True)
    parole = sys.argv[1:] or list(SOGGETTI)
    for i, p in enumerate(parole):
        f = f"{CARTELLA}/{p}.jpg"
        if not os.path.exists(f):
            aspetta_mira()
            t = time.time()
            try:
                dati = genera(p, 1000 + i)
            except Exception as e:
                print("ERRORE", p, e, flush=True)
                continue
            open(f, "wb").write(dati)
            print(f"fatta {p} in {time.time() - t:.0f} s", flush=True)
    from PIL import Image
    for p in parole:
        f = f"{CARTELLA}/{p}.jpg"
        if not os.path.exists(f):
            continue
        im = Image.open(f).convert("RGB")
        im.thumbnail((512, 512))
        b = io.BytesIO()
        im.save(b, "JPEG", quality=82)
        print(f"IMMAGINE {p} {base64.b64encode(b.getvalue()).decode()}", flush=True)

if __name__ == "__main__":
    main()
