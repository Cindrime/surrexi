#!/usr/bin/env python3
"""Trasforma gli esempi «sbagliato → corretto» di Allusive (Kokkob/mira-esempi-addestramento e i file locali
esempi-enigmi.jsonl, esempi_addestramento/*.jsonl) nel formato chat di prepara_dataset.py.
Tiene solo le righe con una correzione vera (corretto non vuoto e diverso da sbagliato).
Uso: converti_esempi.py USCITA.jsonl FILE1.jsonl [FILE2 ...]"""
import hashlib, json, sys

LINGUE = {"it": "italiano", "en": "inglese", "es": "spagnolo", "pt": "portoghese", "fr": "francese", "de": "tedesco"}
usc, visti, n = open(sys.argv[1], "w", encoding="utf-8"), set(), 0
for f in sys.argv[2:]:
    for r in open(f, encoding="utf-8"):
        try:
            e = json.loads(r)
        except ValueError:
            continue
        sb, co = (e.get("sbagliato") or "").strip(), (e.get("corretto") or "").strip()
        if not co or co == sb or e.get("tipo") == "prova":
            continue
        lingua = e.get("lingua") or "it"
        richiesta = (f"Sei Mira e scrivi indizi per il gioco Allusive in {LINGUE.get(lingua, lingua)}. "
                     f"Parola da far indovinare: «{e.get('parola','')}».\nTesto da correggere: {sb}\n"
                     f"Problema: {e.get('motivo','')}\nRiscrivilo corretto, solo il testo.")
        h = hashlib.sha1((richiesta + co).encode()).hexdigest()
        if h in visti:
            continue
        visti.add(h); n += 1
        usc.write(json.dumps({"id": "allusive-" + h[:12], "fonte": "allusive-" + str(e.get("fonte", "")),
                              "licenza": "proprio", "lingua": lingua, "compito": "correzione",
                              "messages": [{"role": "user", "content": richiesta}, {"role": "assistant", "content": co}]},
                             ensure_ascii=False) + "\n")
print("esempi convertiti:", n)
