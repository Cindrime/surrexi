#!/usr/bin/env python3
"""Svela (Allusive): 10 immagini di prova con FLUX.1 schnell sulla A100, una alla volta.
Prima di ogni immagine aspetta che Mira (llama-server, 127.0.0.1:8086) non stia rispondendo a nessuno:
le immagini si fanno solo quando Mira è libera. Non riavvia nulla e non tocca altri servizi.
Salva in /workspace/flux/prove/svela/<parola>.jpg e stampa le miniature in base64 (per l'anteprima)."""
import base64, io, json, os, sys, time, urllib.request

CARTELLA = "/workspace/flux/prove/svela"
STILE = ("dreamy painterly fantasy illustration, deep indigo and violet night palette with warm golden highlights, "
         "soft cinematic glow, a single clear subject in the center, simple uncluttered background, "
         "storybook concept art, highly detailed, no text, no letters, no watermark, no signature, no logo")
SOGGETTI = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "soggetti.json")))
SEME = int(os.environ.get("SEME", "1000"))
RIFAI = os.environ.get("RIFAI", "") == "1"
# ESPORTA=1: non genera niente, stampa solo le immagini già fatte (LATO = lato in pixel)
ESPORTA = os.environ.get("ESPORTA", "") == "1"
LATO = int(os.environ.get("LATO", "512"))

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
        if not ESPORTA and (RIFAI or not os.path.exists(f)):
            aspetta_mira()
            t = time.time()
            try:
                dati = genera(p, SEME + i)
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
        # già nel formato della schermata di Svela (1,35:1): le finte firme negli angoli in basso spariscono
        w, h = im.size
        nh = round(w / 1.35)
        im = im.crop((0, (h - nh) // 2, w, (h - nh) // 2 + nh))
        im.thumbnail((LATO, LATO))
        b = io.BytesIO()
        im.save(b, "WEBP", quality=80, method=6)
        print(f"IMMAGINE {p} {base64.b64encode(b.getvalue()).decode()}", flush=True)

if __name__ == "__main__":
    main()
