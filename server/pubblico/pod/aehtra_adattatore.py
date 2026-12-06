#!/usr/bin/env python3
"""Copia dell'adattatore addestrato sul server principale (1/12/2026).
  aehtra_adattatore.py salva [nota]   -> carica /workspace/aehtra/adattatore sul server
  aehtra_adattatore.py scarica        -> lo riprende dal server se sul pod manca
Il server lo tiene a pezzi da 120 KB; ogni pezzo e' controllato con sha256 finale."""
import hashlib, io, json, os, sys, tarfile, time, urllib.request

SERVER = os.environ.get("AFFINITY_URL", "https://aehtra.giveme1m.it")
TOKEN = os.environ.get("AFFINITY_TOKEN", "")
A = os.environ.get("ADATTATORE", os.environ.get("AEHTRA_DIR", "/workspace/aehtra") + "/adattatore")
# 2/12/2026: ADATTATORE_C=affinity -> l'adattatore degli enigmi di AFFINITY, salvato a parte sul server
SCOMPARTO = os.environ.get("ADATTATORE_C", "")
PEZZO = 120000  # sotto il limite di 128 KiB per valore dello storage del Durable Object
# 2/12/2026: avanzamento del salvataggio per la barra dell'app (tasto «Salva sul server»)
STATO = os.environ.get("SALVA_STATO", "")


def stato(**k):
    if not STATO:
        return
    try:
        k["quando"] = time.strftime("%Y-%m-%dT%H:%M:%S%z")
        k["adattatore"] = SCOMPARTO or "aethra"
        # SALVA_PARTE="1/2": salvataggio di più adattatori di fila (tasto dell'app): la fine la scrive il server
        parte = os.environ.get("SALVA_PARTE", "")
        if parte:
            k["parte"], k["di"] = (int(x) for x in parte.split("/"))
            if k.get("fase") == "fatto":
                k["fase"] = "salvato"
        with open(STATO + ".tmp", "w") as f:
            json.dump(k, f)
        os.replace(STATO + ".tmp", STATO)
    except Exception:
        pass


def http(metodo, coda, dati=None, attesa=120):
    h = {"user-agent": "Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0", "x-aehtra-admin": TOKEN}
    if dati is not None:
        h["content-type"] = "application/octet-stream"
    ultimo = None
    for prova in range(4):
        try:
            q = coda + (("&" if "?" in coda else "?") + "c=" + SCOMPARTO if SCOMPARTO else "")
            rq = urllib.request.Request(SERVER + "/api/aehtra/adattatore" + q, data=dati, headers=h, method=metodo)
            return urllib.request.urlopen(rq, timeout=attesa).read()
        except Exception as e:
            ultimo = e
            time.sleep(3 * (prova + 1))
    raise ultimo


def salva(nota=""):
    if not os.path.exists(A + "/adapter_config.json"):
        stato(fase="errore", messaggio="Sul pod non c'è nessun adattatore da salvare.")
        raise SystemExit("Nessun adattatore da salvare.")
    stato(fase="preparo", fatti=0, totale=0, messaggio="Preparo il pacchetto")
    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz") as t:
        for f in sorted(os.listdir(A)):
            if os.path.isfile(A + "/" + f):
                t.add(A + "/" + f, arcname=f)
    dati = buf.getvalue()
    v = time.strftime("%Y%m%d-%H%M%S")
    n = (len(dati) + PEZZO - 1) // PEZZO
    # la barra conta caricamento + rilettura di controllo: 2n passi in tutto
    for i in range(n):
        http("POST", f"?v={v}&i={i}", dati[i * PEZZO:(i + 1) * PEZZO])
        if i % 10 == 0 or i == n - 1:
            stato(fase="carico", fatti=i + 1, totale=2 * n, messaggio=f"Carico sul server: pezzo {i + 1} di {n}")
    http("POST", f"?v={v}&fine=1", json.dumps({"pezzi": n, "byte": len(dati), "sha256": hashlib.sha256(dati).hexdigest(), "nota": nota}).encode())
    # rilettura di controllo: quello che sta sul server deve essere identico
    if hashlib.sha256(_leggi(v, n)).hexdigest() != hashlib.sha256(dati).hexdigest():
        stato(fase="errore", messaggio="La copia sul server non coincide: riprova.")
        raise SystemExit("La copia sul server non coincide.")
    stato(fase="fatto", fatti=2 * n, totale=2 * n, versione=v, messaggio=f"Salvato: versione {v}, {len(dati) / 1e6:.0f} MB, riletto e identico")
    print(f"Adattatore salvato sul server: versione {v}, {len(dati) / 1e6:.1f} MB in {n} pezzi, riletto e identico.", flush=True)


def _leggi(v, n):
    parti = []
    for i in range(n):
        parti.append(http("GET", f"?v={v}&i={i}"))
        if i % 10 == 0 or i == n - 1:
            stato(fase="controllo", fatti=n + i + 1, totale=2 * n, messaggio=f"Controllo la copia: pezzo {i + 1} di {n}")
    return b"".join(parti)


def scarica():
    if os.path.exists(A + "/adapter_config.json"):
        print("Adattatore già presente sul pod.", flush=True)
        return
    meta = json.loads(http("GET", "") or b"{}")
    if not meta.get("v"):
        print("Sul server non c'è ancora nessun adattatore.", flush=True)
        return
    dati = _leggi(meta["v"], int(meta["pezzi"]))
    if hashlib.sha256(dati).hexdigest() != meta.get("sha256"):
        raise SystemExit("Adattatore scaricato ma rovinato: non lo uso.")
    os.makedirs(A + ".tmp", exist_ok=True)
    with tarfile.open(fileobj=io.BytesIO(dati), mode="r:gz") as t:
        for m in t.getmembers():
            if m.isfile() and "/" not in m.name and not m.name.startswith("."):
                t.extract(m, A + ".tmp")
    os.rename(A + ".tmp", A)
    print(f"Adattatore {meta['v']} scaricato dal server ({len(dati) / 1e6:.1f} MB).", flush=True)


def salva_hf(nota=""):
    """Secondo backup su Hugging Face (repo privata), se nel pod ci sono HF_TOKEN
    con permesso di scrittura e AEHTRA_HF_REPO (es. nomeutente/aehtra-adattatore).
    3/12/2026: anche gli adattatori a parte (ADATTATORE_C, es. affinity) vanno su HF,
    nella stessa repo ma nella cartella col loro nome; quello della chat resta nella radice."""
    tok, repo = os.environ.get("HF_TOKEN", ""), os.environ.get("AEHTRA_HF_REPO", "")
    if not tok or not repo:
        print("Backup su Hugging Face saltato: mancano HF_TOKEN o AEHTRA_HF_REPO nel pod.", flush=True)
        return
    try:
        from huggingface_hub import HfApi
        api = HfApi(token=tok)
        api.create_repo(repo, private=True, exist_ok=True)
        nome = ("AFFINITY" if SCOMPARTO == "affinity" else SCOMPARTO) if SCOMPARTO else "Surrexi"
        api.upload_folder(folder_path=A, repo_id=repo, path_in_repo=(SCOMPARTO or None),
                          commit_message=("Adattatore di " + nome + " " + time.strftime("%Y-%m-%d %H:%M") + " " + nota).strip())
        print("Backup su Hugging Face fatto:", repo + ("/" + SCOMPARTO if SCOMPARTO else ""), flush=True)
    except Exception as e:
        print("Backup su Hugging Face non riuscito:", str(e)[:200], flush=True)


if __name__ == "__main__":
    if not TOKEN:
        raise SystemExit("Manca AFFINITY_TOKEN.")
    if sys.argv[1:2] == ["salva"]:
        try:
            salva(" ".join(sys.argv[2:]))
        except SystemExit:
            raise
        except Exception as e:
            stato(fase="errore", messaggio="Il server non ha accettato il salvataggio: " + str(e)[:150])
            raise
        salva_hf(" ".join(sys.argv[2:]))
    else:
        scarica()
