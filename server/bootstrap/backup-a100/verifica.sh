#!/usr/bin/env bash
# Solo lettura: confronta i file della macchina con l'ultimo backup su Hugging Face (dimensione + impronta)
# e prova a ripristinare i file importanti in una cartella di prova (/tmp, poi cancellata). Nessun token stampato.
set +e
pid=$(pgrep -f archivio-agent.py | head -1)
while IFS= read -r -d '' kv; do case "$kv" in SURREXI2_TOKEN=*|SURREXI_THUNDER_PATH=*|RUNPOD_POD_ID=*|SURREXI_ARCHIVIO_URL=*) export "$kv";; esac; done < /proc/$pid/environ
nice -n 10 /var/lib/surrexi/gestione/venv/bin/python - <<'PY'
import fnmatch, hashlib, importlib.util, json, os, shutil, time, urllib.request
from pathlib import Path
spec = importlib.util.spec_from_file_location("agente", "/var/lib/surrexi/gestione/archivio-agent.py")
a = importlib.util.module_from_spec(spec); spec.loader.exec_module(a)
esclusi = a.ESCLUSI + (a.ESCLUSI_THUNDER if a.THUNDER else [])
p = a.piano("leggi"); hf = p["hf"]; cart = hf["cartella"].rstrip("/") + "/"
from huggingface_hub import HfApi, hf_hub_download
api = HfApi(token=hf["token"])
c = next(c for c in api.list_repo_commits(hf["repo"], repo_type="dataset") if p["id"] in c.title)
t_commit = c.created_at.timestamp()
print("ultimo backup:", c.created_at, c.commit_id[:10], c.title, "| lavoro in corso:", p.get("lavoro"))
remoti = {}
for f in api.list_repo_tree(hf["repo"], repo_type="dataset", path_in_repo=cart.rstrip("/"), recursive=True, revision=c.commit_id):
    if hasattr(f, "size") and f.path.startswith(cart):
        remoti[f.path[len(cart):]] = f
locali = {}
for d, sub, files in os.walk("/workspace"):
    for n in files:
        q = os.path.join(d, n); r = os.path.relpath(q, "/workspace")
        if any(fnmatch.fnmatch(r, e) for e in esclusi) or not os.path.isfile(q): continue
        locali[r] = q
def sha(q, alg):
    h = hashlib.sha256() if alg == "256" else hashlib.sha1()
    if alg == "1": h.update(b"blob %d\0" % os.path.getsize(q))
    with open(q, "rb") as fh:
        for b in iter(lambda: fh.read(1 << 20), b""): h.update(b)
    return h.hexdigest()
uguali, diversi, dopo, mancanti, solo_remoti, saltati = 0, [], [], [], [], 0
for r, q in sorted(locali.items()):
    st = os.stat(q); f = remoti.get(r)
    recente = st.st_mtime > t_commit - 1800
    if f is None:
        (dopo if recente else mancanti).append((r, st.st_size)); continue
    if st.st_size > 3 << 30:
        ok = st.st_size == f.size; saltati += 1
    elif f.lfs:
        ok = st.st_size == f.size and sha(q, "256") == f.lfs.sha256
    else:
        ok = sha(q, "1") == f.blob_id
    if ok: uguali += 1
    else: (dopo if recente else diversi).append((r, st.st_size, f.size))
for r in remoti:
    if r not in locali: solo_remoti.append(r)
print(f"file sulla macchina da salvare: {len(locali)} | nel backup: {len(remoti)} | identici: {uguali} (di cui {saltati} >3 GB solo per dimensione)")
print("MANCANTI nel backup (vecchi di oltre 30 min):", len(mancanti)); [print("  ", x) for x in mancanti[:40]]
print("DIVERSI dal backup (vecchi di oltre 30 min):", len(diversi)); [print("  ", x) for x in diversi[:40]]
print("cambiati/nuovi negli ultimi 30 min prima del backup o dopo (vanno nel prossimo):", len(dopo)); [print("  ", x) for x in dopo[:40]]
print("solo nel backup (cancellati dalla macchina dopo il backup):", len(solo_remoti)); [print("  ", x) for x in solo_remoti[:20]]
# importanti
imp = [r for r in locali if r.startswith(("allusive/lavoro/casi_v", "allusive/lavoro/enigmi_v2", "mira-addestramento/", "esempi-enigmi", "allusive/lavoro/caso", "allusive/lavoro/detective"))]
print("--- file importanti:", len(imp))
for r in sorted(imp):
    f = remoti.get(r); print("  %-70s macchina %9d  backup %9s" % (r, os.path.getsize(locali[r]), f.size if f else "ASSENTE"))
# prova di ripristino in /tmp
dest = Path("/tmp/prova-ripristino"); shutil.rmtree(dest, ignore_errors=True)
prova = sorted(r for r in imp if r in remoti)[:60] + [r for r in ("aehtra/script/aehtra_server.py",) if r in remoti]
ok = ko = 0
for r in prova:
    try:
        loc = hf_hub_download(hf["repo"], cart + r, repo_type="dataset", revision=c.commit_id, token=hf["token"], local_dir=str(dest))
        f = remoti[r]
        h = sha(loc, "256") if f.lfs else sha(loc, "1"); atteso = f.lfs.sha256 if f.lfs else f.blob_id
        if h == atteso and os.path.getsize(loc) == f.size: ok += 1
        else: ko += 1; print("  RIPRISTINO DIVERSO", r)
    except Exception as e:
        ko += 1; print("  RIPRISTINO FALLITO", r, type(e).__name__)
print(f"prova di ripristino in cartella di prova: {ok} riletti identici, {ko} problemi su {len(prova)}")
shutil.rmtree(dest, ignore_errors=True)
PY
