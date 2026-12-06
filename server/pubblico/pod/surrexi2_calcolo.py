"""Calcoli veri per Mira (6/12/2026).

Quando la domanda chiede un conto (somme, medie, percentuali, rate, analisi di
un foglio Excel o CSV allegato) il modello non fa i conti a mente: scrive un
piccolo programma Python, il gateway lo esegue in un ambiente isolato e il
risultato esatto entra nelle istruzioni della risposta normale.

Il pod è condiviso (Surrexi, Allusive, Mira), quindi il programma gira:
- come utente nobody, in una cartella temporanea vuota, con ambiente ripulito;
- con limiti di CPU (8 s), memoria (2 GB), file scritti (5 MB) e processi;
- con un audit hook di Python che blocca rete, sottoprocessi, ctypes e ogni
  file fuori dalla cartella temporanea e dalle librerie di Python.
Se qualcosa manca o fallisce, Mira risponde come prima, senza calcolo.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request

UPSTREAM = "http://127.0.0.1:8086/v1/chat/completions"
MODEL = "Qwen4-35B-A3B"
VENV = os.environ.get("SURREXI2_CALCOLO_VENV", "/workspace/aehtra/venv-calcolo")
NOBODY = 65534
TEMPO = 12  # secondi di orologio per tutto il programma
USCITA_MAX = 4000

_MARCA_FILE = "Considera questo estratto del file"
_PAROLE = re.compile(
    r"\b(calcol\w*|quanto (?:fa|vale|viene|costa|costano|pago|spendo|risparmio|guadagno|ho|resta|rimane)|somm\w*|total\w*|media|medie|mediana|"
    r"percentual\w*|interess\w*|rata|rate|mutuo|sconto|iva|differenz\w*|moltiplic\w*|divid\w*|"
    r"radice|potenza|deviazione|varianza|conta|contare|quant[ie]|massim\w*|minim\w*|crescit\w*|"
    r"statistic\w*|analizz\w*|analisi|ordina\w*|classifica|raggrupp\w*|frequen\w*|"
    r"sum|average|total|calculate|how many|percent\w*)\b", re.I)
_OPERAZIONE = re.compile(r"\d\s*(?:[-+*/×x^]|\*\*)\s*\d|\d\s*%")


def _testo_utente(payload):
    ultimo = payload["messages"][-1]
    return ultimo["content"] if isinstance(ultimo.get("content"), str) else None


def dividi(testo):
    """Separa la domanda dall'eventuale estratto del file mandato dall'app."""
    if _MARCA_FILE not in testo:
        return testo.strip(), None
    domanda = testo.split(_MARCA_FILE, 1)[0]
    domanda = re.sub(r"^\s*Domanda:\s*", "", domanda).strip()
    inizio = testo.find("\n---\n")
    fine = testo.rfind("\n---")
    dati = testo[inizio + 5:fine] if 0 <= inizio < fine else ""
    return domanda, dati


def serve(testo):
    """True se la domanda chiede un calcolo che conviene eseguire davvero."""
    if not testo:
        return False
    domanda, dati = dividi(testo)
    if not domanda or len(domanda) > 600:
        return False
    if dati:
        return bool(_PAROLE.search(domanda))
    numeri = len(re.findall(r"\d+(?:[.,]\d+)?", domanda))
    return numeri >= 2 and bool(_PAROLE.search(domanda) or _OPERAZIONE.search(domanda))


def _anteprima(dati, righe=25):
    linee = [l for l in dati.splitlines() if l.strip()]
    testa = "\n".join(linee[:righe])
    if len(testa) > 3000:
        testa = testa[:3000]
    altro = f"\n… ({len(linee)} righe in tutto)" if len(linee) > righe else ""
    return testa + altro


_ISTRUZIONI_CODICE = (
    "Scrivi un programma Python 3 che calcola con esattezza quello che chiede l'utente. "
    "Variabili già pronte: `dati` (str, il testo completo del file allegato, oppure stringa vuota), "
    "`tabella` (pandas.DataFrame letto da `dati` se è una tabella con intestazione, altrimenti None). "
    "Moduli già importati: math, statistics, datetime, decimal, fractions, json, re, collections, "
    "e se disponibili pandas come pd e numpy come np. "
    "Scrivi i numeri della domanda direttamente nel codice come numeri Python (per esempio 2340 e 17.5): "
    "non estrarli dal testo della domanda con espressioni regolari. "
    "Nei dati del file i numeri possono essere scritti all'italiana (1.234,5): convertili prima di fare i conti. "
    "Stampa con print i risultati, ciascuno con un'etichetta chiara in italiano. "
    "Non usare input(), file, rete o grafici. Rispondi solo con il codice in un blocco ```python."
)


def chiedi_codice(domanda, dati, timeout=40):
    parti = [f"Domanda: {domanda}"]
    if dati:
        parti.append("Anteprima dei dati (il programma riceve il testo completo in `dati`):\n" + _anteprima(dati))
    corpo = {
        "model": MODEL,
        "messages": [{"role": "system", "content": _ISTRUZIONI_CODICE},
                     {"role": "user", "content": "\n\n".join(parti)}],
        "stream": False, "max_tokens": 900, "temperature": 0,
        "chat_template_kwargs": {"enable_thinking": False},
    }
    req = urllib.request.Request(UPSTREAM, data=json.dumps(corpo).encode(),
                                 headers={"Content-Type": "application/json"}, method="POST")
    with urllib.request.urlopen(req, timeout=timeout) as r:
        risposta = json.load(r)
    testo = ((risposta.get("choices") or [{}])[0].get("message") or {}).get("content") or ""
    m = re.search(r"```(?:python|py)?\s*\n([\s\S]*?)```", testo)
    codice = (m.group(1) if m else testo).strip()
    return codice if codice and len(codice) < 12000 else None


# Programma che prepara l'ambiente, installa l'audit hook e poi esegue il codice.
# Gira con python -I (niente variabili PYTHON*, niente cartella utente).
_GUARDIANO = r'''
import sys, os, io
CWD = os.path.realpath(os.getcwd())
dati = open("dati.txt", encoding="utf-8").read()
codice = open("programma.py", encoding="utf-8").read()
import math, statistics, datetime, decimal, fractions, json, re, collections, itertools, functools, csv, random
try:
    import numpy as np
    import pandas as pd
except Exception:
    np = pd = None
tabella = None
if pd is not None and dati.strip():
    prima = dati.strip().splitlines()[0]
    sep = "\t" if "\t" in prima else (";" if prima.count(";") > prima.count(",") else ",")
    if prima.count(sep) >= 1:
        try:
            tabella = pd.read_csv(io.StringIO(dati), sep=sep, engine="python")
        except Exception:
            tabella = None
LETTURA = tuple(os.path.realpath(p) for p in sys.path if p and os.path.isdir(p)) + (CWD,)
VIETATI = ("socket.", "subprocess.", "os.system", "os.exec", "os.spawn", "os.posix_spawn", "os.fork",
           "os.forkpty", "os.kill", "os.killpg", "ctypes.", "os.remove", "os.unlink", "os.rename", "os.rmdir",
           "os.mkdir", "os.chmod", "os.chown", "os.link", "os.symlink", "os.truncate", "os.putenv",
           "os.unsetenv", "os.chdir", "os.setuid", "os.setgid", "shutil.", "webbrowser.", "urllib.",
           "http.", "ftplib.", "smtplib.", "imaplib.", "poplib.", "telnetlib.", "sys.addaudithook",
           "sys.setprofile", "sys.settrace", "cpython.", "pty.", "resource.setrlimit", "mmap.", "fcntl.")
MODULI_VIETATI = {"ctypes", "_ctypes", "cffi", "_posixsubprocess", "subprocess", "socket", "_socket",
                  "ssl", "_ssl", "multiprocessing", "_multiprocessing", "pty", "mmap", "fcntl", "resource"}
def _dentro(p, basi):
    return any(p == b or p.startswith(b + os.sep) for b in basi)
def _guardia(evento, args):
    if evento.startswith(VIETATI):
        raise PermissionError("operazione non consentita nel calcolo: " + evento)
    if evento == "import" and args and str(args[0]).split(".")[0] in MODULI_VIETATI:
        raise PermissionError("modulo non consentito nel calcolo: " + str(args[0]))
    if evento == "open":
        percorso, modo, flags = args[0], args[1], args[2]
        if isinstance(percorso, int):
            return
        if isinstance(percorso, bytes):
            percorso = percorso.decode(errors="replace")
        p = os.path.realpath(str(percorso))
        scrive = (modo and any(c in str(modo) for c in "wax+")) or (isinstance(flags, int) and flags & (os.O_WRONLY | os.O_RDWR | os.O_CREAT | os.O_APPEND | os.O_TRUNC))
        if not _dentro(p, (CWD,) if scrive else LETTURA):
            raise PermissionError("file non consentito nel calcolo")
    if evento in ("os.listdir", "os.scandir", "glob.glob", "os.walk") and args:
        p = os.path.realpath(str(args[0] if args[0] is not None else "."))
        if not _dentro(p, LETTURA):
            raise PermissionError("cartella non consentita nel calcolo")
sys.addaudithook(_guardia)
spazio = {"__name__": "__main__", "dati": dati, "tabella": tabella, "pd": pd, "np": np,
          "math": math, "statistics": statistics, "datetime": datetime, "decimal": decimal,
          "fractions": fractions, "json": json, "re": re, "collections": collections,
          "itertools": itertools, "functools": functools, "csv": csv, "random": random}
exec(compile(codice, "programma.py", "exec"), spazio)
'''


def _python():
    p = os.path.join(VENV, "bin", "python3")
    return p if os.access(p, os.X_OK) else sys.executable


def esegui(codice, dati="", timeout=TEMPO):
    """Esegue [codice] isolato. Restituisce (ok, uscita)."""
    cartella = tempfile.mkdtemp(prefix="mira-calcolo-")
    try:
        os.chmod(cartella, 0o700)
        for nome, contenuto in (("programma.py", codice), ("dati.txt", dati or ""), ("guardiano.py", _GUARDIANO)):
            with open(os.path.join(cartella, nome), "w", encoding="utf-8") as f:
                f.write(contenuto)
        radice = os.geteuid() == 0
        if radice:
            for nome in os.listdir(cartella):
                os.chown(os.path.join(cartella, nome), NOBODY, NOBODY)
            os.chown(cartella, NOBODY, NOBODY)
        limiti = ["prlimit", "--cpu=8", "--as=2147483648", "--fsize=5242880", "--nofile=64", "--core=0", "--nproc=64", "--"]
        if not shutil.which("prlimit"):
            limiti = []
        # Priorità bassa: il pod ha pochi core e Mira (llama-server) deve restare veloce.
        if shutil.which("nice"):
            limiti = ["nice", "-n", "15"] + limiti
        env = {"PATH": "/usr/bin:/bin", "HOME": cartella, "LANG": "C.UTF-8", "OMP_NUM_THREADS": "1",
               "OPENBLAS_NUM_THREADS": "1", "MKL_NUM_THREADS": "1", "MPLCONFIGDIR": cartella}
        extra = {"user": NOBODY, "group": NOBODY, "extra_groups": []} if radice else {}
        try:
            r = subprocess.run(limiti + [_python(), "-I", "guardiano.py"], cwd=cartella, env=env,
                               capture_output=True, timeout=timeout, start_new_session=True, **extra)
        except subprocess.TimeoutExpired:
            return False, "Il calcolo ha superato il tempo massimo."
        uscita = r.stdout.decode("utf-8", errors="replace").strip()
        errore = r.stderr.decode("utf-8", errors="replace").strip()
        if r.returncode != 0:
            ultima = errore.splitlines()[-1] if errore else f"uscita {r.returncode}"
            return False, ultima[:400]
        if len(uscita) > USCITA_MAX:
            uscita = uscita[:USCITA_MAX] + "\n…"
        return bool(uscita), uscita
    finally:
        shutil.rmtree(cartella, ignore_errors=True)


def arricchisci(payload):
    """Se serve, esegue il calcolo e aggiunge il risultato alle istruzioni di sistema.
    Restituisce il payload (modificato o no). Non solleva mai eccezioni."""
    try:
        testo = _testo_utente(payload)
        if not serve(testo):
            return payload
        domanda, dati = dividi(testo)
        codice = chiedi_codice(domanda, dati)
        if not codice:
            return payload
        ok, uscita = esegui(codice, dati or "")
        if not ok and "Error" in uscita:
            # un secondo tentativo con l'errore: spesso è una colonna chiamata in modo diverso
            codice = chiedi_codice(domanda + f"\n\nIl programma precedente ha dato questo errore: {uscita}. Correggilo.", dati)
            if codice:
                ok, uscita = esegui(codice, dati or "")
        if not ok:
            return payload
        sistema = payload["messages"][0]
        sistema["content"] += (
            "\n\nIl server ha eseguito davvero un programma Python per questa domanda. "
            "Questi risultati sono esatti: usali così come sono, non rifare i conti a mente "
            "e dì che i numeri vengono da un calcolo eseguito. Risultati:\n" + uscita)
    except Exception:
        pass
    return payload
