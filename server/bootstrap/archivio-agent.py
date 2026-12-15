"""Supervisore del disco portabile: backup e ripristino su Hugging Face.

Il server decide quando salvare (ogni N minuti, prima di un trasferimento o di
un'eliminazione) e quale copia ripristinare su una macchina nuova. Ogni backup è
un commit nel dataset privato, nella cartella macchine/<provider>-<id>.
"""
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import tempfile
import time
import urllib.request
import urllib.error
import hmac
import hashlib

ROOT = Path(os.environ.get("SURREXI_VOLUME", "/workspace"))
BASE = os.environ.get("SURREXI_ARCHIVIO_URL", "https://aehtra.cindrime.eu/archivio-istanze/").rstrip("/") + "/"
def _token():
    """Chiave della macchina verso il server. Un pod adottato dal Worker (non comprato dal pannello) ha solo
    AFFINITY_TOKEN: la chiave si ricava come fa il gateway (HMAC dell'id del pod), invece di fermarsi con KeyError."""
    t = os.environ.get("SURREXI2_TOKEN", "")
    if not t and os.environ.get("AFFINITY_TOKEN") and os.environ.get("RUNPOD_POD_ID"):
        t = hmac.new(os.environ["AFFINITY_TOKEN"].encode(), ("surrexi2-pod:" + os.environ["RUNPOD_POD_ID"]).encode(),
                     hashlib.sha256).hexdigest()
    return t


TOKEN = _token()
STATO = ROOT / ".surrexi-volume.json"
# File che si riscaricano da soli o che cambiano di continuo: non vanno nel backup.
# (huggingface_hub usa fnmatch: «*» attraversa anche le sottocartelle.)
ESCLUSI = [STATO.name, "cache-huggingface/*", "*.part", "*.tmp", "*.lock", "*__pycache__/*",
           "surrexi2-qwen4/*.gguf", "surrexi2-qwen4/runtime-*", "*.git/*",
           # Hugging Face rifiuta le cartelle .cache/ e .huggingface/ (es. /workspace/.cache/pip):
           # con una sola di queste il backup falliva per intero.
           ".cache/*", "*/.cache/*", ".huggingface/*", "*/.huggingface/*",
           # Registri che crescono di continuo (7/12/2026): aehtra/surrexi2.log superava i 10 MB, andava su LFS e
           # cambiava tra impronta e caricamento → HF rifiutava ogni commit («LFS pointer ... does not exist»)
           # e il backup è rimasto fermo 8 ore. Non sono dati: restano sulla macchina.
           "aehtra/*.log", "*/log/*.log", "mira-significato/*.log", "flux/*.log", "video/*.log"]
# Su Thunder la macchina si spegne da sola dopo un po' senza lavoro (salva, poi viene cancellata):
# il backup deve essere rapido, quindi restano fuori modelli e ambienti che gli script riscaricano
# da soli all'avvio. Su RunPod la copia resta completa come prima.
ESCLUSI_THUNDER = ["flux/modelli/*", "flux/venv/*", "video/modelli/*", "video/venv/*",
                   "mira-significato/hf/*", "mira-significato/venv*", "aehtra/venv-*",
                   # ambiente Python dell'addestramento (7/12): si ricrea; gli adattatori invece restano nel backup
                   "mira-addestramento/venv/*"]
THUNDER = bool(os.environ.get("SURREXI_THUNDER_PATH")) and not os.environ.get("RUNPOD_POD_ID")


def piano(azione, **dati):
    richiesta = urllib.request.Request(BASE + "piano", data=json.dumps(dict(azione=azione, **dati)).encode(),
        # Cloudflare rifiuta lo user-agent predefinito di urllib (errore 1010): come gli altri script del pod.
        headers={"Authorization": "Bearer " + TOKEN, "Content-Type": "application/json",
                 "User-Agent": "Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0"})
    with urllib.request.urlopen(richiesta, timeout=30) as r:
        return json.load(r)


def _api(p):
    from huggingface_hub import HfApi
    return HfApi(token=p["hf"]["token"])


# File grandi che cambiavano durante il caricamento: esclusi dai giri successivi (vedi salva).
INSTABILI = []


def salva(p):
    hf = p["hf"]
    api = _api(p)
    api.create_repo(hf["repo"], repo_type="dataset", private=True, exist_ok=True)
    try:
        commit = api.upload_folder(repo_id=hf["repo"], repo_type="dataset", folder_path=str(ROOT),
                                   path_in_repo=hf["cartella"],
                                   ignore_patterns=ESCLUSI + INSTABILI + (ESCLUSI_THUNDER if THUNDER else []),
                                   delete_patterns=["*"],  # i file cancellati sulla macchina spariscono anche dalla copia
                                   commit_message="surrexi job %s host %s" % (p["lavoro"]["id"], p["id"]))
    except Exception as errore:
        # Un registro grande cambiato a metà caricamento fa rifiutare l'intero commit, a ogni giro: si salta
        # dai giri successivi SOLO se è un registro (.log). Un file di dati non viene mai saltato: il backup
        # resta fallito e lo dice, invece di risultare «riuscito» senza quel file.
        prefisso = "Offending file: - " + hf["cartella"].rstrip("/") + "/"
        for riga in str(errore).splitlines():
            if prefisso in riga:
                colpevole = riga.split(prefisso, 1)[1].strip()
                if colpevole.endswith(".log") and colpevole not in INSTABILI:
                    INSTABILI.append(colpevole)
                    print("Registro escluso dal backup perché cambia durante il caricamento:", colpevole, flush=True)
                elif colpevole:
                    print("BACKUP FALLITO: file di dati cambiato durante il caricamento:", colpevole, flush=True)
        raise
    return commit.oid


# Su Thunder il ripristino salta ambienti Python e cache: sono decine di migliaia di file piccoli
# (Hugging Face blocca oltre 5000 richieste ogni 5 minuti, visto il 6/12/2026) e gli script li
# ricreano da soli. I download restano in una cartella fissa, così dopo un blocco si riprende.
RIPRISTINO_SALTA = ["*/venv/*", "*/venv-*/*", "*/venv*/*", "*/__pycache__/*", "*/site-packages/*",
                    "*/cache-huggingface/*", "*/mira-significato/hf/*"]
CARTELLA_RIPRISTINO = Path(os.environ.get("SURREXI_RIPRISTINO", "/var/lib/surrexi/ripristino"))


def ripristina(p):
    if p["snapshot"]:
        from huggingface_hub import snapshot_download
        cartella = p.get("copiaCartella") or p["hf"]["cartella"]
        if THUNDER:
            dest = CARTELLA_RIPRISTINO / p["snapshot"]
            dest.mkdir(parents=True, exist_ok=True)
            try:
                snapshot_download(p["hf"]["repo"], repo_type="dataset", revision=p["snapshot"], token=p["hf"]["token"],
                                  allow_patterns=[cartella + "/**"], ignore_patterns=RIPRISTINO_SALTA,
                                  local_dir=str(dest), max_workers=4)
            except Exception as errore:
                if "429" in str(errore):
                    time.sleep(300)  # finestra di Hugging Face: si riprende dopo, senza perdere i file già scaricati
                raise
            sorgente = dest / cartella
            if sorgente.is_dir():
                shutil.copytree(sorgente, ROOT, dirs_exist_ok=True)
            shutil.rmtree(dest, ignore_errors=True)
        else:
            with tempfile.TemporaryDirectory(dir=str(ROOT.parent) if ROOT.parent.exists() else None) as tmp:
                snapshot_download(p["hf"]["repo"], repo_type="dataset", revision=p["snapshot"], token=p["hf"]["token"],
                                  allow_patterns=[cartella + "/**"], local_dir=tmp)
                sorgente = Path(tmp) / cartella
                if sorgente.is_dir():
                    shutil.copytree(sorgente, ROOT, dirs_exist_ok=True)
    tmp = STATO.with_suffix(".tmp")
    tmp.write_text(json.dumps({"id": p["id"], "snapshot": p["snapshot"]}))
    tmp.replace(STATO)


def ferma(proc):
    if not proc:
        return
    try:
        os.killpg(proc.pid, signal.SIGTERM)
        fine = time.monotonic() + 20
        while time.monotonic() < fine:
            proc.poll()
            os.killpg(proc.pid, 0)
            time.sleep(0.25)
        os.killpg(proc.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    proc.wait()


def avvia(p):
    env = {**os.environ, "SURREXI_MODELLI": "mira"}
    # Chiave Hugging Face ristretta al dataset delle macchine: serve a scaricare l'adattatore g9 se manca sul disco
    # (surrexi2_avvio.sh). Passa solo nell'ambiente, non viene mai scritta nei registri.
    token = ((p.get("hf") or {}).get("token") if isinstance(p, dict) else None)
    if token and not env.get("HF_TOKEN"):
        env["HF_TOKEN"] = token
    repo = ((p.get("hf") or {}).get("repo") if isinstance(p, dict) else None)
    if repo and not env.get("HF_REPO"):
        env["HF_REPO"] = repo
    return subprocess.Popen(["bash", str(Path(__file__).with_name("inferenza.sh"))], start_new_session=True, env=env)


def _json(url):
    with urllib.request.urlopen(url, timeout=2) as r:
        return json.load(r)


def occupata():
    """True se la macchina sta lavorando: Mira scrive, immagini o video in corso, oppure gira un
    lavoro di Allusive (Detective, enigmi). Serve al server per lo spegnimento automatico su Thunder."""
    try:
        if any(s.get("is_processing") for s in _json("http://127.0.0.1:8086/slots")):
            return True
    except (OSError, ValueError, TypeError, AttributeError):
        pass
    for url, chiavi in (("http://127.0.0.1:8020/stato", ("transformer_gpu", "in_attesa_gpu")),
                        ("http://127.0.0.1:8021/stato", ("sulla_gpu", "in_attesa_gpu", "in_coda"))):
        try:
            stato = _json(url)
            if any(stato.get(k) for k in chiavi):
                return True
        except (OSError, ValueError, TypeError, AttributeError):
            pass
    allusive = str(ROOT / "allusive")
    for proc in Path("/proc").iterdir():
        if not proc.name.isdigit():
            continue
        try:
            if os.readlink(proc / "cwd").startswith(allusive) or allusive.encode() in (proc / "cmdline").read_bytes():
                return True
        except OSError:
            continue
    return False


def giro(stato):
    """Un giro del supervisore. Il processo di inferenza sta in «stato» e non nel valore di ritorno: se il
    backup fallisce non si perde, e non si rilancia inferenza.sh a ogni giro (visto il 7/12: un tentativo
    di avvio ogni 40 s con «address already in use»)."""
    processo = stato.get("processo")
    try:
        p = piano("leggi", occupata=occupata()) if THUNDER else piano("leggi")
    except urllib.error.HTTPError as errore:
        if errore.code not in (401, 403, 404):
            raise
        # Pod non registrato nel servizio di backup (adottato dal Worker): niente copie su Hugging Face,
        # ma Mira parte lo stesso e si rilancia se si ferma.
        if processo is None or processo.poll() is not None:
            print("Pod non registrato per il backup: avvio Mira senza archivio.", flush=True)
            processo = avvia({})
        stato["processo"] = processo
        return processo
    if p.get("attendi"):
        return processo
    locale = json.loads(STATO.read_text()) if STATO.exists() else {}
    if locale.get("id") != p["id"] or locale.get("snapshot") != p.get("snapshot"):
        ripristina(p)
    if not p.get("pronto"):
        piano("ripristinato", snapshot=p.get("snapshot"))
    if p.get("fermo"):
        ferma(processo)
        processo = None
    elif processo is None or processo.poll() is not None:
        processo = avvia(p)
    stato["processo"] = processo
    if p.get("lavoro"):
        snapshot = salva(p)
        piano("conferma", job=p["lavoro"]["id"], snapshot=snapshot)
    return processo


def esegui():
    stato = {}
    while True:
        try:
            giro(stato)
        except Exception as errore:
            print("Archivio in attesa:", type(errore).__name__, errore, flush=True)
            try:
                piano("errore")
            except Exception:
                pass
        time.sleep(15)


if __name__ == "__main__":
    esegui()
