#!/usr/bin/env python3
"""Backup su Hugging Face con verifica riletta (programma «Addestra Mira», 13/12/2026).

Carica in Kokkob/surrexi-macchine (dataset privato), sotto DEST, le cartelle giri/, esami/, dati/ e adattatori/
(tranne i giri1 scaricati dal backup e i file d'ottimizzatore), poi rilegge l'elenco da Hugging Face e confronta
ogni file per impronta: sha256 per i file grandi (LFS), sha1 «blob» git per quelli piccoli.
Esito in ESITO (json): {"verificato": true/false, "file": n, "uguali": n, "mancanti": [...], "diversi": [...]}.
Uso: salva_verifica.py RADICE DEST ESITO
"""
import hashlib, json, os, sys
from huggingface_hub import HfApi

REPO = "Kokkob/surrexi-macchine"
radice, dest, esito_file = sys.argv[1], sys.argv[2].strip("/"), sys.argv[3]
api = HfApi()
CARTELLE = ["giri", "esami", "dati", "adattatori"]


def salta(rel):
    return "optimizer" in rel or rel.startswith("adattatori/giro1/")


locali = {}
for c in CARTELLE:
    base = os.path.join(radice, c)
    for d, _, files in os.walk(base):
        for f in files:
            q = os.path.join(d, f); rel = os.path.relpath(q, radice)
            if not salta(rel):
                locali[rel] = q
print(f"file da salvare: {len(locali)}", flush=True)
if not locali:
    json.dump({"verificato": False, "file": 0, "errore": "niente da salvare"}, open(esito_file, "w")); sys.exit(1)

for c in CARTELLE:
    if os.path.isdir(os.path.join(radice, c)):
        print(f"carico {c}/ …", flush=True)
        api.upload_folder(repo_id=REPO, repo_type="dataset", folder_path=os.path.join(radice, c),
                          path_in_repo=f"{dest}/{c}", ignore_patterns=["optimizer*", "giro1/**"] if c == "adattatori" else ["optimizer*"],
                          commit_message=f"Addestra Mira (PC): {dest}/{c}")

print("rileggo da Hugging Face e confronto le impronte …", flush=True)
remoti = {f.path[len(dest) + 1:]: f for f in api.list_repo_tree(REPO, repo_type="dataset", path_in_repo=dest,
                                                                 recursive=True, expand=True) if hasattr(f, "size")}


def impronta(q, git):
    h = hashlib.sha1() if git else hashlib.sha256()
    if git:
        h.update(b"blob %d\0" % os.path.getsize(q))
    with open(q, "rb") as fh:
        for b in iter(lambda: fh.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


uguali, mancanti, diversi = 0, [], []
for rel, q in sorted(locali.items()):
    f = remoti.get(rel)
    if f is None:
        mancanti.append(rel); continue
    ok = (f.size == os.path.getsize(q) and impronta(q, False) == f.lfs.sha256) if f.lfs else impronta(q, True) == f.blob_id
    uguali += ok
    if not ok:
        diversi.append(rel)
esito = {"verificato": not mancanti and not diversi, "file": len(locali), "uguali": uguali,
         "mancanti": mancanti[:20], "diversi": diversi[:20], "dove": f"https://huggingface.co/datasets/{REPO}/tree/main/{dest}"}
json.dump(esito, open(esito_file, "w"), ensure_ascii=False)
print(f"file {len(locali)} | uguali su HF {uguali} | mancanti {len(mancanti)} | diversi {len(diversi)}", flush=True)
sys.exit(0 if esito["verificato"] else 1)
