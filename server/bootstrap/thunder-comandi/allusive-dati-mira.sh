#!/usr/bin/env bash
# Dati di addestramento per Mira, solo licenze «citazione»: Aya Dataset (Apache 2.0, scritto a mano; NON la Aya Collection)
# e OpenAssistant oasst2 (Apache 2.0). Solo IT, EN, ES, PT, FR, DE. Prepara i file, NON addestra (decide la chat principale).
# Uscita: /workspace/allusive/addestramento_mira/ (conversazioni .jsonl, conteggi, CREDITI.txt). Non cancella nulla.
# Log: /workspace/allusive-dati-mira.log
set -uo pipefail
exec >>/workspace/allusive-dati-mira.log 2>&1
echo "=== avvio $(date -u)"
O=/workspace/allusive/addestramento_mira; VENV=/root/allusive_ft_venv; C=/root/allusive_dati_cache
mkdir -p "$O" "$C"
[[ -x $VENV/bin/python ]] || python3 -m venv "$VENV"
"$VENV/bin/pip" -q install huggingface_hub pyarrow 2>&1 | tail -2
nice -n 19 "$VENV/bin/python" - "$O" "$C" <<'PY'
import gzip, json, os, sys, collections
import pyarrow.parquet as pq
from huggingface_hub import snapshot_download, hf_hub_download
O, C = sys.argv[1], sys.argv[2]
LINGUE = {"it": "Italian", "en": "English", "es": "Spanish", "pt": "Portuguese", "fr": "French", "de": "German"}
ISO3 = {"ita": "it", "eng": "en", "spa": "es", "por": "pt", "fra": "fr", "deu": "de"}
conti = collections.Counter()

# 1) Aya Dataset (solo la parte scritta a mano)
d = snapshot_download("CohereForAI/aya_dataset", repo_type="dataset", allow_patterns=["data/train-*", "README.md"], cache_dir=C)
with open(os.path.join(O, "aya_dataset.jsonl"), "w") as f:
    for root, _, files in os.walk(os.path.join(d, "data")):
        for nome in sorted(files):
            if not nome.endswith(".parquet"):
                continue
            t = pq.read_table(os.path.join(root, nome)).to_pylist()
            for r in t:
                lc = ISO3.get(r.get("language_code", "")) or next((k for k, v in LINGUE.items() if v == r.get("language")), None)
                if not lc or not r.get("inputs") or not r.get("targets"):
                    continue
                f.write(json.dumps({"fonte": "aya_dataset", "lingua": lc, "messages": [
                    {"role": "user", "content": r["inputs"]}, {"role": "assistant", "content": r["targets"]}]}, ensure_ascii=False) + "\n")
                conti[("aya", lc)] += 1

# 2) OpenAssistant oasst2: per ogni albero si segue la risposta migliore (rank più basso), solo alberi «ready»
p = hf_hub_download("OpenAssistant/oasst2", "2023-11-05_oasst2_ready.trees.jsonl.gz", repo_type="dataset", cache_dir=C)
def migliore(figli, ruolo):
    c = [x for x in figli or [] if x.get("role") == ruolo and not x.get("deleted") and x.get("review_result", True) is not False]
    return sorted(c, key=lambda x: (x.get("rank") is None, x.get("rank") or 0))[0] if c else None
with gzip.open(p, "rt") as g, open(os.path.join(O, "oasst2.jsonl"), "w") as f:
    for riga in g:
        t = json.loads(riga)
        nodo = t.get("prompt")
        if not nodo or nodo.get("lang") not in LINGUE:
            continue
        msgs = []
        while nodo:
            msgs.append({"role": "user", "content": nodo["text"]})
            ris = migliore(nodo.get("replies"), "assistant")
            if not ris:
                break
            msgs.append({"role": "assistant", "content": ris["text"]})
            nodo = migliore(ris.get("replies"), "prompter")
        if len(msgs) >= 2 and msgs[-1]["role"] == "assistant":
            f.write(json.dumps({"fonte": "oasst2", "lingua": t["prompt"]["lang"], "messages": msgs}, ensure_ascii=False) + "\n")
            conti[("oasst2", t["prompt"]["lang"])] += 1

with open(os.path.join(O, "conteggi.json"), "w") as f:
    json.dump({"%s_%s" % k: v for k, v in sorted(conti.items())}, f, indent=1)
print(json.dumps({"%s_%s" % k: v for k, v in sorted(conti.items())}))
PY
cat > "$O/CREDITI.txt" <<'TXT'
Dati di addestramento di Mira (cartella addestramento_mira) — solo licenze con obbligo di citazione

1) Aya Dataset — Cohere For AI (Aya Open Science Initiative), licenza Apache 2.0.
   https://huggingface.co/datasets/CohereForAI/aya_dataset — solo la parte scritta a mano (non la Aya Collection,
   che contiene traduzioni di dataset con licenze diverse). Lingue tenute: it, en, es, pt, fr, de.
   Citazione: Singh et al. (2024), «Aya Dataset: An Open-Access Collection for Multilingual Instruction Tuning», arXiv:2402.06619.
2) OpenAssistant Conversations Release 2 (oasst2) — LAION / OpenAssistant, licenza Apache 2.0.
   https://huggingface.co/datasets/OpenAssistant/oasst2 — file «ready», per ogni conversazione la risposta meglio classificata.
   Citazione: Köpf et al. (2023), «OpenAssistant Conversations — Democratizing Large Language Model Alignment», arXiv:2304.07327.
TXT
ls -la "$O"; du -sh "$O"
echo "fine $(date -u)"
