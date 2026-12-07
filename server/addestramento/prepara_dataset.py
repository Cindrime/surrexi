#!/usr/bin/env python3
"""
Prepara i dataset approvati per l'addestramento di Mira in un formato JSONL unico.

Formato di ogni riga (uguale per tutti i dataset):
  {"id", "fonte", "licenza", "citazione", "lingua", "compito",
   "messages": [{"role": "user"|"assistant"|"system", "content": "..."}], "meta": {...}}

compito: "gioco_detective" | "gioco_enigma" | "gioco_fatti" | "chat" | "correzione" | "storie"

Uso:
  python3 prepara_dataset.py --elenco                       # mostra i dataset e l'ordine di priorità
  python3 prepara_dataset.py --dataset musr --lotto 500     # prossimo lotto di un dataset
  python3 prepara_dataset.py --ciclo --lotto 2000           # ciclo continuo per priorità, si ferma con il file STOP
  python3 prepara_dataset.py --dataset coedit --da-file campione.jsonl   # prova su un file locale

Ogni dataset ricorda dove era arrivato (stato.json), quindi ogni chiamata prende materiale NUOVO.
Doppioni scartati anche tra un lotto e l'altro (visti.txt). Per ogni lotto scrive un resoconto di qualità.

Requisiti sul pod: pip install pyarrow huggingface_hub requests
Variabile facoltativa HF_TOKEN per scaricare da Hugging Face.
"""
import argparse, csv, gzip, hashlib, io, json, os, re, sys, time, unicodedata, ast
from collections import Counter

LINGUE = ["it", "en", "es", "pt", "fr", "de"]
ISO3 = {"ita": "it", "eng": "en", "spa": "es", "por": "pt", "fra": "fr", "fre": "fr", "deu": "de", "ger": "de"}

# ---------------------------------------------------------------- filtri di qualità
# frasi con cui un modello dice chi è: Mira ha la sua identità, quindi queste risposte si scartano.
# I nomi ambigui (Claude, Gemini, Llama, Mistral) NON sono nella lista: possono comparire in enigmi e storie.
IDENTITA = re.compile(
    r"\b(openai|chatgpt|gpt-?[345](\.5)?|anthropic|open ?assistant)\b"
    r"|as an ai( language model)?|i am an ai\b|i'm an ai\b|i'm a language model|"
    r"come (modello linguistico|intelligenza artificiale)|sono un modello linguistico|soy un modelo de lenguaje|"
    r"como (modelo de lenguaje|inteligencia artificial)|en tant qu'(ia|intelligence artificielle)|"
    r"als (ki|künstliche intelligenz|sprachmodell)\b|sou um modelo de linguagem",
    re.I)
EMAIL = re.compile(r"[\w.+-]+@[\w-]+\.[\w.]+")
TELEFONO = re.compile(r"(\+\d{2}[\s.-]?)?\(?\d{2,4}\)?[\s.-]?\d{3,4}[\s.-]?\d{3,4}\b")
# elenco volutamente corto: parole che in un gioco per tutti non devono comparire
VIETATE = re.compile(
    r"\b(porn\w*|pornogra\w*|nsfw|hentai|incest\w*|pedofil\w*|pedophil\w*|rape|stupro|violaci[oó]n|vergewaltig\w*|"
    r"nigger|negro di merda|faggot|frocio|suicide method|metodo per suicidarsi|how to make a bomb|come costruire una bomba)\b",
    re.I)

STOP = {
    "it": "il lo la gli le di che non per una con sono come anche più questo della nel alla".split(),
    "en": "the and of to is that it for with was are this have you not but".split(),
    "es": "el la los las de que y en por una con para es no como más pero".split(),
    "pt": "o os de que e em um uma para com não por mais como é ao das dos".split(),
    "fr": "le la les de des et un une est que pour dans pas qui sur avec au".split(),
    "de": "der die das und ist nicht ein eine zu den mit von sich auf für dem".split(),
}


def lingua_probabile(testo):
    parole = re.findall(r"[a-zàâäçéèêëîïôöùûüñãõœß']+", testo.lower())
    if len(parole) < 12:
        return None
    conta = {l: sum(1 for p in parole if p in set(s)) for l, s in STOP.items()}
    migliore = max(conta, key=conta.get)
    totale = sum(conta.values()) or 1
    if conta[migliore] < 3 or conta[migliore] / totale < 0.45:
        return None
    return migliore


def pulisci(t):
    t = unicodedata.normalize("NFC", str(t or ""))
    t = t.replace("\r\n", "\n").replace("\r", "\n")
    t = re.sub(r"[ \t]+", " ", t)
    t = re.sub(r"\n{3,}", "\n\n", t)
    return t.strip()


LIMITI = {  # caratteri della risposta dell'assistente (min, max)
    "gioco_detective": (800, 12000), "gioco_enigma": (2, 2500), "gioco_fatti": (1, 300),
    "chat": (20, 8000), "correzione": (5, 4000), "storie": (200, 6000),
}


def controlla(rec):
    """Ritorna None se il record va bene, altrimenti il motivo dello scarto."""
    msgs = rec["messages"]
    if not msgs or msgs[-1]["role"] != "assistant":
        return "struttura"
    for m in msgs:
        m["content"] = pulisci(m["content"])
        if not m["content"]:
            return "vuoto"
    risposte = " ".join(m["content"] for m in msgs if m["role"] == "assistant")
    tutto = " ".join(m["content"] for m in msgs)
    lo, hi = (1, 300) if rec["meta"].get("solo_risposta") else LIMITI.get(rec["compito"], (1, 10000))
    if not (lo <= len(msgs[-1]["content"]) <= hi):
        return "lunghezza"
    if IDENTITA.search(risposte):
        return "identita_altro_modello"
    if EMAIL.search(tutto) or (rec["compito"] in ("chat", "correzione") and TELEFONO.search(tutto)):
        return "dati_personali"
    if VIETATE.search(tutto):
        return "contenuto_inadatto"
    if rec["lingua"] in STOP and rec["compito"] in ("chat", "storie", "gioco_detective"):
        lp = lingua_probabile(risposte)
        if lp and lp != rec["lingua"]:
            return "lingua_sbagliata"
    if len(set(risposte.split())) < 0.2 * max(1, len(risposte.split())) and len(risposte.split()) > 40:
        return "ripetitivo"
    return None


def impronta(rec):
    testo = " ".join(m["content"] for m in rec["messages"]).lower()
    testo = re.sub(r"\W+", " ", testo).strip()
    return hashlib.sha1(testo.encode("utf-8")).hexdigest()[:20]


# ---------------------------------------------------------------- scaricamento
def hf_file(repo, nome):
    from huggingface_hub import hf_hub_download
    return hf_hub_download(repo_id=repo, filename=nome, repo_type="dataset", token=os.environ.get("HF_TOKEN"))


def url_file(url, cartella):
    import requests
    os.makedirs(cartella, exist_ok=True)
    dest = os.path.join(cartella, re.sub(r"[^\w.-]", "_", url.split("/")[-1]))
    if not os.path.exists(dest):
        r = requests.get(url, timeout=300)
        r.raise_for_status()
        open(dest, "wb").write(r.content)
    return dest


def righe_parquet(percorsi, colonne=None):
    import pyarrow.parquet as pq
    for p in percorsi:
        f = pq.ParquetFile(p)
        for b in f.iter_batches(batch_size=1000, columns=colonne):
            for r in b.to_pylist():
                yield r


def righe_jsonl(percorso):
    apri = gzip.open if percorso.endswith(".gz") else open
    with apri(percorso, "rt", encoding="utf-8") as f:
        for riga in f:
            riga = riga.strip()
            if riga:
                yield json.loads(riga)


# ---------------------------------------------------------------- adattatori per dataset
def rec(fonte, ident, lingua, compito, messages, meta=None):
    d = DATASET[fonte]
    return {"id": f"{fonte}:{ident}", "fonte": fonte, "licenza": d["licenza"], "citazione": d["citazione"],
            "lingua": lingua, "compito": compito, "messages": messages, "meta": meta or {}}


def src_musr(cache, da_file=None):
    p = da_file or hf_file("TAUR-Lab/MuSR", "murder_mystery.csv")
    with open(p, encoding="utf-8", newline="") as f:
        for i, r in enumerate(csv.DictReader(f)):
            yield i, r


def conv_musr(i, r):
    try:
        scelte = ast.literal_eval(r["choices"])
    except Exception:
        return []
    colpevole = r["answer_choice"].strip()
    if colpevole not in scelte:
        return []
    narr = r["narrative"]
    if len(narr) < 800:
        return []
    altri = [s for s in scelte if s != colpevole]
    out = [rec("musr", f"{i}-scrivi", "en", "gioco_detective", [
        {"role": "user", "content": (f"Write a short murder mystery for a detective game. Suspects: {', '.join(scelte)}. "
                                     f"The culprit must be {colpevole}, but give every suspect a plausible motive, means or "
                                     f"opportunity, and hide fair clues so a careful reader can work it out. Do not reveal the answer.")},
        {"role": "assistant", "content": narr}], {"colpevole": colpevole, "sospettati": scelte})]
    out.append(rec("musr", f"{i}-risolvi", "en", "gioco_detective", [
        {"role": "user", "content": f"{narr}\n\n{r['question']} Choices: {', '.join(scelte)}."},
        {"role": "assistant", "content": f"{colpevole}."}], {"colpevole": colpevole, "innocenti": altri, "solo_risposta": True}))
    return out


def src_altered(cache, da_file=None):
    p = da_file or hf_file("marcodsn/altered-riddles", "benchmark.jsonl")
    for r in righe_jsonl(p):
        yield r["id"], r


def _norm(s):
    return re.sub(r"\W+", " ", str(s).lower()).strip()


def conv_altered(i, r):
    orig_ok = {_norm(x) for x in r.get("original_accepted_answers") or [r["original_answer"]]}
    if _norm(r["altered_answer"]) in orig_ok:      # l'indizio aggiunto non cambia davvero la risposta
        return []
    if len(r.get("altered_reasoning", "")) < 40:
        return []
    alt = ", ".join(x for x in r.get("altered_competing_answers") or [] if _norm(x) != _norm(r["altered_answer"]))
    out = [rec("altered", f"{i}-modifica", "en", "gioco_enigma", [
        {"role": "user", "content": (f"Riddle: \"{r['original_riddle']}\" (answer: {r['original_answer']}). "
                                     "Change or add one clue so the answer becomes something else, then explain why the old answer no longer fits.")},
        {"role": "assistant", "content": (f"New riddle: \"{r['altered_riddle']}\"\nAnswer: {r['altered_answer']}\n"
                                          f"Why: {r['altered_reasoning']}" + (f"\nOther answers that could still be accepted: {alt}" if alt else ""))}],
        {"tipo": r.get("type"), "generato_da": r.get("source")})]
    out.append(rec("altered", f"{i}-risolvi", "en", "gioco_enigma", [
        {"role": "user", "content": f"Solve this riddle and explain the clues: {r['altered_riddle']}"},
        {"role": "assistant", "content": f"{r['altered_answer']}. {r['altered_reasoning']}"}], {"tipo": r.get("type")}))
    return out


SI_NO = {"it": ("Sì", "No"), "en": ("Yes", "No"), "es": ("Sí", "No"), "pt": ("Sim", "Não"), "fr": ("Oui", "Non"), "de": ("Ja", "Nein")}


def src_mintaka(cache, da_file=None):
    if da_file:
        files = [da_file]
    else:
        base = "https://raw.githubusercontent.com/amazon-science/mintaka/main/data/"
        files = [url_file(base + n, cache) for n in ("mintaka_train.json", "mintaka_dev.json")]
    for p in files:
        for r in json.load(open(p, encoding="utf-8")):
            yield r["id"], r


def conv_mintaka(i, r, lingue=LINGUE):
    a = r["answer"]
    out = []
    for l in lingue:
        dom = r["question"] if l == "en" else (r.get("translations") or {}).get(l)
        if not dom:
            continue
        risp = None
        if a["answerType"] == "entity" and a.get("answer"):
            etichette = [(e.get("label") or {}).get(l) for e in a["answer"]]
            if all(etichette):
                risp = ", ".join(etichette)
        elif a["answerType"] == "boolean" and isinstance(a.get("answer"), list) and a["answer"]:
            risp = SI_NO[l][0] if a["answer"][0] in (True, "True", "true") else SI_NO[l][1]
        elif a["answerType"] in ("numerical", "date", "string") and a.get("answer"):
            v = a["answer"][0] if isinstance(a["answer"], list) else a["answer"]
            if isinstance(v, (int, float, str)) and not isinstance(v, bool):
                risp = str(v)
        if not risp:
            continue
        out.append(rec("mintaka", f"{i}-{l}", l, "gioco_fatti", [
            {"role": "user", "content": dom}, {"role": "assistant", "content": risp}],
            {"categoria": r.get("category"), "complessita": r.get("complexityType"),
             "wikidata": [e.get("name") for e in (a.get("answer") or []) if isinstance(e, dict)]}))
    return out


def src_oasst2(cache, da_file=None):
    p = da_file or hf_file("OpenAssistant/oasst2", "2023-11-05_oasst2_ready.trees.jsonl.gz")
    for r in righe_jsonl(p):
        yield r.get("message_tree_id"), r


def _buono(m):
    return (not m.get("deleted")) and m.get("review_result", True) is not False and not m.get("synthetic")


def conv_oasst2(i, albero, lingue=LINGUE):
    radice = albero.get("prompt") or {}
    l = radice.get("lang")
    if l not in lingue or not _buono(radice):
        return []
    msgs, nodo = [], radice
    while nodo:
        msgs.append({"role": "user" if nodo["role"] == "prompter" else "assistant", "content": nodo["text"]})
        figli = [c for c in nodo.get("replies") or [] if _buono(c) and c.get("lang", l) == l]
        if not figli:
            break
        figli.sort(key=lambda c: (c.get("rank") is None, c.get("rank") if c.get("rank") is not None else 99))
        nodo = figli[0]
    while msgs and msgs[-1]["role"] != "assistant":
        msgs.pop()
    if len(msgs) < 2:
        return []
    return [rec("oasst2", i, l, "chat", msgs, {"turni": len(msgs)})]


def src_aya(cache, da_file=None):
    if da_file:
        it = righe_jsonl(da_file)
    else:
        it = righe_parquet([hf_file("CohereLabs/aya_dataset", "data/train-00000-of-00001.parquet")])
    for n, r in enumerate(it):
        yield n, r


def conv_aya(i, r, lingue=LINGUE):
    l = ISO3.get(str(r.get("language_code", "")).lower(), str(r.get("language_code", "")).lower()[:2])
    if l not in lingue:
        return []
    return [rec("aya", i, l, "chat", [{"role": "user", "content": r["inputs"]}, {"role": "assistant", "content": r["targets"]}],
                {"tipo_annotazione": r.get("annotation_type")})]


SMOL_PARTI = ["smol-magpie-ultra", "smol-constraints", "smol-rewrite", "smol-summarize"]


def src_smoltalk(cache, da_file=None):
    if da_file:
        for n, r in enumerate(righe_jsonl(da_file)):
            yield n, r
        return
    from huggingface_hub import list_repo_files
    tutti = list_repo_files("HuggingFaceTB/smoltalk", repo_type="dataset", token=os.environ.get("HF_TOKEN"))
    # si alternano le 4 parti a turno, così ogni lotto ne contiene un po' di ognuna
    iteratori = []
    for parte in SMOL_PARTI:
        files = sorted(f for f in tutti if f.startswith(f"data/{parte}/train-") and f.endswith(".parquet"))
        iteratori.append((parte, righe_parquet(hf_file("HuggingFaceTB/smoltalk", f) for f in files)))
    n = 0
    while iteratori:
        for parte, itr in list(iteratori):
            try:
                r = next(itr)
            except StopIteration:
                iteratori.remove((parte, itr))
                continue
            r["_parte"] = parte
            yield n, r
            n += 1


def conv_smoltalk(i, r):
    msgs = [{"role": m["role"], "content": m["content"]} for m in r["messages"] if m["role"] in ("user", "assistant", "system")]
    return [rec("smoltalk", i, "en", "chat", msgs, {"parte": r.get("_parte") or r.get("source")})]


def src_coedit(cache, da_file=None):
    p = da_file or hf_file("grammarly/coedit", "train.jsonl")
    for r in righe_jsonl(p):
        yield r["_id"], r


def conv_coedit(i, r):
    if _norm(r["src"].split(":", 1)[-1]) == _norm(r["tgt"]):
        return []
    return [rec("coedit", i, "en", "correzione", [{"role": "user", "content": r["src"]}, {"role": "assistant", "content": r["tgt"]}],
                {"compito_originale": r.get("task")})]


def src_simplestories(cache, da_file=None):
    if da_file:
        it = righe_jsonl(da_file)
    else:
        from huggingface_hub import list_repo_files
        files = sorted(f for f in list_repo_files("SimpleStories/SimpleStories", repo_type="dataset", token=os.environ.get("HF_TOKEN"))
                       if f.startswith("data/train-") and f.endswith(".parquet"))
        it = righe_parquet(hf_file("SimpleStories/SimpleStories", f) for f in files)
    for n, r in enumerate(it):
        yield n, r


def conv_simplestories(i, r):
    storia = r.get("story") or r.get("text")
    if not storia:
        return []
    dettagli = [f"{k}: {r[k]}" for k in ("topic", "theme", "style", "feature", "persona") if r.get(k)]
    richiesta = "Write a short story" + (" (" + "; ".join(dettagli) + ")." if dettagli else ".")
    return [rec("simplestories", i, "en", "storie", [{"role": "user", "content": richiesta}, {"role": "assistant", "content": storia}])]


# ordine = priorità del ciclo continuo; quota = righe grezze lette al massimo per giro del ciclo
DATASET = {
    "musr": dict(sorgente=src_musr, converti=conv_musr, priorita=1, quota=500, licenza="CC BY 4.0",
                 citazione="MuSR, Sprague et al., ICLR 2024 (TAUR-Lab/MuSR)", nota="250 gialli, inglese"),
    "altered": dict(sorgente=src_altered, converti=conv_altered, priorita=2, quota=1400, licenza="Apache-2.0",
                    citazione="Altered Riddles, marcodsn (marcodsn/altered-riddles)", nota="700 indovinelli modificati, inglese"),
    "mintaka": dict(sorgente=src_mintaka, converti=conv_mintaka, priorita=3, quota=1000, licenza="CC BY 4.0",
                    citazione="Mintaka, Sen et al., COLING 2022 (Amazon)", nota="domande-risposte nelle 6 lingue"),
    "oasst2": dict(sorgente=src_oasst2, converti=conv_oasst2, priorita=4, quota=3000, licenza="Apache-2.0",
                   citazione="OpenAssistant Conversations 2 (OpenAssistant/oasst2)", nota="dialoghi umani, 6 lingue"),
    "aya": dict(sorgente=src_aya, converti=conv_aya, priorita=5, quota=3000, licenza="Apache-2.0",
                citazione="Aya Dataset, Cohere Labs (CohereLabs/aya_dataset)", nota="domande-risposte umane, 6 lingue"),
    "smoltalk": dict(sorgente=src_smoltalk, converti=conv_smoltalk, priorita=6, quota=2000, licenza="Apache-2.0",
                     citazione="SmolTalk, Hugging Face (solo smol-magpie-ultra, smol-constraints, smol-rewrite, smol-summarize)",
                     nota="chat sintetica inglese, rispetto dei vincoli"),
    "coedit": dict(sorgente=src_coedit, converti=conv_coedit, priorita=7, quota=1000, licenza="Apache-2.0",
                   citazione="CoEdIT, Raheja et al. 2023 (grammarly/coedit)", nota="correzione e riscrittura, inglese"),
    "simplestories": dict(sorgente=src_simplestories, converti=conv_simplestories, priorita=8, quota=500, licenza="MIT",
                          citazione="SimpleStories, Finke et al. 2025", nota="storie brevi inglesi"),
}


# ---------------------------------------------------------------- motore
def carica_stato(cartella):
    p = os.path.join(cartella, "stato.json")
    return json.load(open(p)) if os.path.exists(p) else {}


def salva_stato(cartella, stato):
    p = os.path.join(cartella, "stato.json")
    tmp = p + ".tmp"
    json.dump(stato, open(tmp, "w"), indent=1)
    os.replace(tmp, p)


def carica_visti(cartella):
    p = os.path.join(cartella, "visti.txt")
    return set(open(p).read().split()) if os.path.exists(p) else set()


def lavora(nome, args, stato, visti):
    d = DATASET[nome]
    pos = 0 if args.da_file else stato.get(nome, {}).get("posizione", 0)
    if not args.da_file and stato.get(nome, {}).get("finito"):
        return 0, True
    os.makedirs(args.uscita, exist_ok=True)
    cache = os.path.join(args.uscita, "_cache")
    out_path = os.path.join(args.uscita, f"{nome}.jsonl" if not args.da_file else f"{nome}.prova.jsonl")
    scarti, per_lingua, per_compito, lunghezze = Counter(), Counter(), Counter(), []
    tenuti, letti, finito = 0, 0, True
    esempi_scartati = []
    with open(out_path, "a", encoding="utf-8") as out:
        for n, (ident, grezzo) in enumerate(d["sorgente"](cache, args.da_file)):
            if n < pos:
                continue
            if letti >= args.lotto:
                finito = False
                break
            letti += 1
            kwargs = {"lingue": args.lingue} if d["converti"] in (conv_mintaka, conv_oasst2, conv_aya) else {}
            for r in d["converti"](ident, grezzo, **kwargs):
                motivo = controlla(r)
                if not motivo:
                    h = impronta(r)
                    if h in visti:
                        motivo = "doppione"
                    else:
                        visti.add(h)
                if motivo:
                    scarti[motivo] += 1
                    if len(esempi_scartati) < 5:
                        esempi_scartati.append({"motivo": motivo, "id": r["id"], "inizio": r["messages"][-1]["content"][:160]})
                    continue
                out.write(json.dumps(r, ensure_ascii=False) + "\n")
                tenuti += 1
                per_lingua[r["lingua"]] += 1
                per_compito[r["compito"]] += 1
                lunghezze.append(len(r["messages"][-1]["content"]))
    if not args.da_file:
        stato[nome] = {"posizione": pos + letti, "finito": finito, "tenuti_totali": stato.get(nome, {}).get("tenuti_totali", 0) + tenuti,
                       "ultimo_lotto": time.strftime("%Y-%m-%d %H:%M:%S")}
        open(os.path.join(args.uscita, "visti.txt"), "w").write("\n".join(sorted(visti)))
    resoconto = {"dataset": nome, "letti": letti, "tenuti": tenuti, "scartati": dict(scarti), "per_lingua": dict(per_lingua),
                 "per_compito": dict(per_compito),
                 "lunghezza_media_risposta": round(sum(lunghezze) / len(lunghezze)) if lunghezze else 0,
                 "esempi_scartati": esempi_scartati, "finito": finito, "file": out_path}
    with open(os.path.join(args.uscita, "resoconti.jsonl"), "a", encoding="utf-8") as f:
        f.write(json.dumps({"quando": time.strftime("%Y-%m-%d %H:%M:%S"), **resoconto}, ensure_ascii=False) + "\n")
    print(json.dumps(resoconto, ensure_ascii=False, indent=1))
    return tenuti, finito


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dataset", choices=list(DATASET))
    ap.add_argument("--ciclo", action="store_true", help="tutti i dataset per priorità, a giri, finché esiste il file STOP o sono finiti")
    ap.add_argument("--elenco", action="store_true")
    ap.add_argument("--lotto", type=int, default=1000, help="righe grezze da leggere per dataset a ogni giro")
    ap.add_argument("--uscita", default="/workspace/mira-dati")
    ap.add_argument("--lingue", default=",".join(LINGUE))
    ap.add_argument("--da-file", help="prova su un file locale invece di scaricare (stato non aggiornato)")
    ap.add_argument("--pausa", type=int, default=60, help="secondi tra un giro e l'altro nel ciclo")
    args = ap.parse_args()
    args.lingue = [l.strip() for l in args.lingue.split(",") if l.strip()]

    if args.elenco:
        for n, d in sorted(DATASET.items(), key=lambda x: x[1]["priorita"]):
            print(f"{d['priorita']}. {n:14} {d['licenza']:10} {d['nota']}")
        return
    os.makedirs(args.uscita, exist_ok=True)
    stato, visti = carica_stato(args.uscita), carica_visti(args.uscita)
    if args.dataset:
        lavora(args.dataset, args, stato, visti)
        if not args.da_file:
            salva_stato(args.uscita, stato)
        return
    if args.ciclo:
        stop = os.path.join(args.uscita, "STOP")
        while not os.path.exists(stop):
            tutti_finiti = True
            for n, d in sorted(DATASET.items(), key=lambda x: x[1]["priorita"]):
                if os.path.exists(stop):
                    break
                lotto_salvato = args.lotto
                args.lotto = min(args.lotto, d["quota"])
                try:
                    _, fin = lavora(n, args, stato, visti)
                except Exception as e:  # un dataset che non scarica non ferma gli altri
                    print(f"[{n}] errore: {e}", file=sys.stderr)
                    fin = False
                args.lotto = lotto_salvato
                salva_stato(args.uscita, stato)
                tutti_finiti = tutti_finiti and fin
            if tutti_finiti:
                print("Tutti i dataset approvati sono stati letti fino in fondo.")
                break
            time.sleep(args.pausa)
        return
    ap.print_help()


if __name__ == "__main__":
    main()
