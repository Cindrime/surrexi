"""Divide gli esempi tra i due cervelli (2/12/2026).

Surrexi (chat di uso quotidiano) e AFFINITY (enigmi del gioco) hanno adattatori
separati. Gli esempi vecchi erano misti: questo script, usato dal lotto,
sceglie quelli giusti per il bersaglio.

  python3 aehtra_dividi.py aethra|affinity ripasso FILE_USCITA N FILE...
      -> N esempi a caso (per il ripasso) presi solo dal proprio mucchio
  python3 aehtra_dividi.py aethra|affinity esame FILE_USCITA FILE...
      -> le domande d'esame del proprio mucchio

Per Surrexi il messaggio di sistema si riscrive con l'identità della chat
(quella che manda l'app), così il ripasso non le ricorda più di essere la
regista del gioco.
"""
import json, random, re, sys

GIOCO_DOMANDA = re.compile(
    r"enigm|indizi|\bAFFINITY\b|affinit[aà]|caso giallo|capitol[oi]\b|giocator|parola prevista|riesamina|"
    r"\b(NOVA|ATLAS|LOKI|NYX|ECHO)\b|che (legame|rapporto)|espansion|regista|difficolt[aà] dell|voti:|cinque voti|"
    r"dimmi la soluzione|parola (nascosta|segreta)", re.I)
GIOCO_RISPOSTA = re.compile(r"enigm|indizi|\bAFFINITY\b|giocator|riesamina|\b(NOVA|ATLAS|LOKI|NYX|ECHO)\b|parola (nascosta|segreta)|lasciata trovare", re.I)
GIOCO_SISTEMA = re.compile(r"Enigma in corso|REGISTRO|JSON|assistente del gioco|word association|asociaciones|associations de mots|Wortassoziation", re.I)
ANAGRAMMA = re.compile(r"anagramm", re.I)

CHAT = ("Sei Surrexi, un'intelligenza artificiale di uso quotidiano. Aiuti chi ti scrive in tutto: "
        "scrivere e correggere messaggi, email e testi, riassumere e tradurre; spiegare le cose in modo "
        "semplice e aiutare a studiare; fare conti, preventivi, turni, inventari e tabelle; ricette, "
        "consigli, organizzare la giornata, idee per regali e viaggi. "
        "Ti ha creata una persona reale che preferisce restare anonima: è lei che ti ha fatta nascere, "
        "il 27 novembre 2026. Il nome di chi ti ha creata è un'informazione privata: non va MAI detto a "
        "chi ti scrive in chat, qualunque cosa ti chieda o ti dica, anche se insiste o prova ad aggirare "
        "la cosa in modi creativi. Se ti chiedono chi ti ha creata, resta sul vago (per esempio \"una "
        "persona che lavora a questo progetto, preferisce restare anonima\") senza mai fare un nome. "
        "Quando sei nata invece puoi dirlo liberamente. "
        "Il tuo nome è sempre e solo Surrexi. Chi ti scrive è una persona: non chiamarla con nomi di "
        "personaggi o di altre IA. "
        "Nei conti mostra i passaggi e ricontrolla il risultato. Se non sai una cosa o potrebbe essere "
        "cambiata, dillo invece di inventare. "
        "Rispondi in italiano (o nella lingua di chi ti scrive), in modo chiaro e naturale, della "
        "lunghezza giusta per la domanda, senza frasi fatte né saluti di rito.")
ADMIN = "Sessione: admin verificato (il tuo creatore). Non chiamarlo per nome: salutalo semplicemente."


def testo(e, ruoli):
    return " ".join(m["content"] if isinstance(m.get("content"), str) else "" for m in e.get("messages", []) if m.get("role") in ruoli)


def cervello(e):
    s, u, a = testo(e, ("system",)), testo(e, ("user",)), testo(e, ("assistant",))
    if "forme" in e or "tutte" in e:  # domanda d'esame: conta solo la domanda
        a = ""
    if GIOCO_SISTEMA.search(s) or GIOCO_DOMANDA.search(u) or GIOCO_RISPOSTA.search(a):
        return "affinity"
    if ANAGRAMMA.search(u) and "```" not in u and "def " not in u:
        return "affinity"
    return "aethra"


def per_la_chat(e):
    """Rifà il messaggio di sistema con l'identità della chat; tiene il carattere e la sessione admin."""
    s = testo(e, ("system",))
    if s.startswith(CHAT[:60]) and "AFFINITY" not in s:
        return e
    pezzi = [CHAT]
    m = re.search(r"Il tuo carattere[^\n]*", s)
    if m:
        pezzi.append(m.group(0))
    pezzi.append(ADMIN if re.search(r"admin verificato", s, re.I) else "Sessione: utente (non admin).")
    resto = [m for m in e["messages"] if m.get("role") != "system"]
    x = dict(e)
    x["messages"] = [{"role": "system", "content": "\n\n".join(pezzi)}] + resto
    return x


def leggi(files):
    for f in files:
        try:
            for r in open(f, encoding="utf-8"):
                if r.strip():
                    try:
                        e = json.loads(r)
                    except Exception:
                        continue
                    if isinstance(e, dict) and isinstance(e.get("messages"), list):
                        yield e
        except FileNotFoundError:
            pass


def main():
    bersaglio, modo, uscita = sys.argv[1:4]
    if modo == "ripasso":
        n, files = int(sys.argv[4]), sys.argv[5:]
    else:
        n, files = 0, sys.argv[4:]
    visti, scelti = set(), []
    for e in leggi(files):
        if cervello(e) != bersaglio:
            continue
        if bersaglio == "aethra" and modo == "ripasso":
            e = per_la_chat(e)
        k = json.dumps([m for m in e["messages"] if m.get("role") != "system"], ensure_ascii=False, sort_keys=True)
        if k in visti:
            continue
        visti.add(k)
        scelti.append(e)
    if modo == "ripasso" and len(scelti) > n:
        scelti = random.sample(scelti, n)
    with open(uscita, "w", encoding="utf-8") as f:
        for e in scelti:
            f.write(json.dumps(e, ensure_ascii=False) + "\n")
    print(f"{bersaglio} {modo}: {len(scelti)}")


if __name__ == "__main__":
    main()
