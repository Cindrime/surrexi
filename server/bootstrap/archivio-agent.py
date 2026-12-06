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

ROOT = Path(os.environ.get("SURREXI_VOLUME", "/workspace"))
BASE = os.environ.get("SURREXI_ARCHIVIO_URL", "https://aehtra.giveme1m.it/archivio-istanze/").rstrip("/") + "/"
TOKEN = os.environ["SURREXI2_TOKEN"]
STATO = ROOT / ".surrexi-volume.json"
# File che si riscaricano da soli o che cambiano di continuo: non vanno nel backup.
# (huggingface_hub usa fnmatch: «*» attraversa anche le sottocartelle.)
ESCLUSI = [STATO.name, "cache-huggingface/*", "*.part", "*.tmp", "*.lock", "*__pycache__/*",
           "surrexi2-qwen4/*.gguf", "surrexi2-qwen4/runtime-*", "*.git/*",
           # Hugging Face rifiuta le cartelle .cache/ e .huggingface/ (es. /workspace/.cache/pip):
           # con una sola di queste il backup falliva per intero.
           ".cache/*", "*/.cache/*", ".huggingface/*", "*/.huggingface/*"]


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


def salva(p):
    hf = p["hf"]
    api = _api(p)
    api.create_repo(hf["repo"], repo_type="dataset", private=True, exist_ok=True)
    commit = api.upload_folder(repo_id=hf["repo"], repo_type="dataset", folder_path=str(ROOT),
                               path_in_repo=hf["cartella"], ignore_patterns=ESCLUSI,
                               delete_patterns=["*"],  # i file cancellati sulla macchina spariscono anche dalla copia
                               commit_message="surrexi job %s host %s" % (p["lavoro"]["id"], p["id"]))
    return commit.oid


def ripristina(p):
    if p["snapshot"]:
        from huggingface_hub import snapshot_download
        cartella = p.get("copiaCartella") or p["hf"]["cartella"]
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
    env = {**os.environ, "SURREXI_MODELLI": p.get("modelli") or "entrambe"}
    return subprocess.Popen(["bash", str(Path(__file__).with_name("inferenza.sh"))], start_new_session=True, env=env)


def giro(processo):
    p = piano("leggi")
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
    if p.get("lavoro"):
        snapshot = salva(p)
        piano("conferma", job=p["lavoro"]["id"], snapshot=snapshot)
    return processo


def esegui():
    processo = None
    while True:
        try:
            processo = giro(processo)
        except Exception as errore:
            print("Archivio in attesa:", type(errore).__name__, errore, flush=True)
            try:
                piano("errore")
            except Exception:
                pass
        time.sleep(15)


if __name__ == "__main__":
    esegui()
