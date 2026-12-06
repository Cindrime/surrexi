#!/usr/bin/env python3
"""Avvio automatico di Surrexi sul pod RunPod.

All'accensione:
  1. ritira dal server i feedback nuovi (dall'ultima volta);
  2. se ci sono abbastanza correzioni, fa un breve riaddestramento (LoRA);
  3. avvia Surrexi (porta 8000);
  4. le fa creare un lotto di enigmi, li controlla e li carica sul server
     (vanno ai giocatori solo dopo l'approvazione dell'admin nell'app);
     poi riscrive gli indizi che l'admin ha segnalato come sbagliati (anche
     ogni 10 minuti finché il pod è acceso) e impara dagli errori;
  5. finché il pod resta acceso, ripete i passi 1-2-4 a intervalli (senza
     bisogno di spegnere e riaccendere): se ci sono abbastanza correzioni
     nuove, si riaddestra di nuovo da sola e riavvia il proprio server con
     l'adattatore aggiornato, segnalando al sito quando lo ha fatto.

Variabili (impostale in RunPod → Edit Pod → Environment Variables):
  AFFINITY_TOKEN     chiave del server (obbligatoria)
  MODELLO            cartella del modello di Surrexi (default /workspace/aehtra/aehtra-qwen3.5-9b-merged;
                     se la cartella non esiste, aehtra_server.py e aehtra_addestra.py scaricano
                     direttamente da Hugging Face usando MODELLO_HF, default Qwen/Qwen3.5-9B)
  MIN_ESEMPI         correzioni minime per riaddestrare (default 20)
  MAX_ESEMPI_PER_CICLO  tetto di esempi usati in un solo riaddestramento: se la
                     coda è più lunga, il resto aspetta i cicli successivi
                     invece di arrivare tutto insieme (default 60)
  ENIGMI             quanti enigmi creare a ogni ciclo (default 30)
  INTERVALLO_ORE     ogni quante ore ripetere il ciclo di controllo/riaddestramento (default 2)
"""
import datetime
import os
# 1/12/2026: niente kernel scaricati dall'hub (chiedono un triton più nuovo di quello di torch);
# vale anche per i processi figli (addestramento, valutazione, server).
os.environ.setdefault("USE_HUB_KERNELS", "0")
os.environ.setdefault("DISABLE_KERNEL_MAPPING", "1")
import json, os, random, re, shutil, subprocess, sys, time, urllib.request, urllib.error, urllib.parse

SERVER = os.environ.get("AFFINITY_URL", "https://aehtra.giveme1m.it")
TOKEN = os.environ.get("AFFINITY_TOKEN", "")
# Nell'URL il token va sempre con l'escape: se contiene lettere accentate o
# simboli (es. ò, é, °, £) urllib va in errore ("'ascii' codec can't encode...")
# perché scrive la richiesta assumendo caratteri ASCII nell'indirizzo.
TOKEN_URL = urllib.parse.quote(TOKEN, safe="")
BASE = os.environ.get("AEHTRA_DIR", "/workspace/aehtra")
MODELLO = os.environ.get("MODELLO", "/workspace/aehtra/aehtra-qwen3.5-9b-merged")
ADATTATORE = BASE + "/adattatore"
N_BACKUP = 2  # quante versioni precedenti tenere a rotazione (oltre non serve: occupano solo spazio)
STATO_RIADDESTRAMENTO = BASE + "/stato_riaddestramento.json"  # letto da aehtra_server.py per /salute
FB = BASE + "/feedback"
MIN_ESEMPI = int(os.environ.get("MIN_ESEMPI", "20"))
MAX_ESEMPI_PER_CICLO = int(os.environ.get("MAX_ESEMPI_PER_CICLO", "60"))
N_ENIGMI = int(os.environ.get("ENIGMI", "30"))
PORTA = int(os.environ.get("PORTA", "8000"))
INTERVALLO = float(os.environ.get("INTERVALLO_ORE", "2")) * 3600
ENIGMI_OGNI = float(os.environ.get("ENIGMI_ORE", "1")) * 3600
# Enigmi separati da Surrexi (2/12/2026): li crea un servizio a parte (aehtra_enigmi.py) con
# cartella, registro e stato suoi; qui restano chat, feedback e addestramento.
# ENIGMI_SEPARATI=0 riporta tutto com'era (gli enigmi tornano dentro questo ciclo).
ENIGMI_SEPARATI = os.environ.get("ENIGMI_SEPARATI", "1") != "0"
# Strada del server usata per gli enigmi: aehtra_enigmi.py la cambia in /enigmi/completions,
# così il server sa che sono enigmi e fa passare prima la chat.
STRADA_ENIGMI = "/v1/chat/completions"
NOME = "aehtra"


def cartella_backup(i):
    return BASE + f"/adattatore_backup_{i}"


def log(*a):
    print(time.strftime("%H:%M:%S"), *a, flush=True)


def http(metodo, url, dati=None, attesa=60):
    # Cloudflare blocca le richieste con lo user-agent di default di urllib
    # ("Python-urllib/3.x") con un 403: ne mettiamo uno realistico.
    corpo = None if dati is None else json.dumps(dati, ensure_ascii=False).encode()
    req = urllib.request.Request(url, data=corpo, method=metodo, headers={
        "content-type": "application/json",
        "user-agent": "Mozilla/5.0 (X11; Linux x86_64) AehtraPod/1.0",
    })
    with urllib.request.urlopen(req, timeout=attesa) as r:
        return json.loads(r.read().decode())


# ---------------------------------------------------------------- 1. feedback
def ritira_feedback():
    os.makedirs(FB, exist_ok=True)
    f_cur = FB + "/cursore.txt"
    da = int(open(f_cur).read().strip()) if os.path.exists(f_cur) else 0
    nuovi = []
    while True:
        r = http("GET", f"{SERVER}/api/fb/eventi?da={da}&k={TOKEN_URL}")
        ev = r.get("eventi", [])
        if not ev:
            break
        nuovi += ev
        da = r["n"]
    if nuovi:
        with open(FB + "/feedback.jsonl", "a") as f:
            for e in nuovi:
                f.write(json.dumps(e, ensure_ascii=False) + "\n")
        open(f_cur, "w").write(str(da))
    # le correzioni e le conferme diventano esempi per imparare
    esempi = []
    for e in nuovi:
        q, a = e.get("domanda"), e.get("risposta_giusta") or (e.get("risposta") if e.get("tipo") == "conferma" else None)
        # dal 1/12/2026 correzioni e conferme passano dall'approvazione dell'admin
        # (vedi ritira_approvati): qui non diventano più esempi da sole
        if False and e.get("tipo") in ("correzione", "conferma") and isinstance(q, str) and isinstance(a, str) and a.strip():
            esempi.append({"messages": [{"role": "user", "content": q}, {"role": "assistant", "content": a.strip()}]})
    # indizi corretti da Surrexi dopo una segnalazione dell'admin e poi approvati:
    # diventano esempi per riconoscere l'errore e per scrivere l'indizio giusto
    for e in nuovi:
        if e.get("tipo") != "indizio_corretto":
            continue
        parola, prima, dopo, motivo = e.get("parola"), e.get("prima"), e.get("dopo"), e.get("motivo")
        if not all(isinstance(x, str) and x.strip() for x in (parola, prima, dopo, motivo)):
            continue
        indizi = e.get("indizi") or []
        k = int(e.get("indice", 0)) + 1
        esempi.append({"messages": [
            {"role": "user", "content": f"Controlla questo indizio di AFFINITY per la parola «{parola}»: «{prima}». Va bene?"},
            {"role": "assistant", "content": f"No: {motivo}. Meglio così: «{dopo}»."}]})
        esempi.append({"messages": [
            {"role": "user", "content": f"Scrivi l'indizio numero {k} di 5 (dal più vago al più preciso) per la parola «{parola}» di AFFINITY."
                + (" Gli altri indizi sono: " + " | ".join(x for j, x in enumerate(indizi) if j != k - 1) if indizi else "")},
            {"role": "assistant", "content": dopo}]})
    if esempi:
        with open(FB + "/esempi_da_imparare.jsonl", "a") as f:
            for x in esempi:
                f.write(json.dumps(x, ensure_ascii=False) + "\n")
    log(f"Feedback nuovi: {len(nuovi)} (esempi da imparare: {len(esempi)})")
    return len(nuovi)


def ritira_approvati():
    """Correzioni/conferme approvate dall'admin (pannello Addestramento) -> esempi."""
    os.makedirs(FB, exist_ok=True)
    f_cur = FB + "/approvati_cursore.txt"
    da = int(open(f_cur).read().strip()) if os.path.exists(f_cur) else 0
    esempi = []
    while True:
        r = http("GET", f"{SERVER}/api/aehtra/feedback-approvati?da={da}&k={TOKEN_URL}")
        ev = r.get("eventi", [])
        if r.get("n", da) == da:
            break
        for e in ev:
            q = e.get("domanda")
            a = e.get("risposta_giusta") or (e.get("risposta") if e.get("tipo") == "conferma" else None)
            if isinstance(q, str) and isinstance(a, str) and a.strip():
                esempi.append({"messages": [{"role": "user", "content": q}, {"role": "assistant", "content": a.strip()}]})
        da = r["n"]
    if esempi:
        with open(FB + "/esempi_da_imparare.jsonl", "a") as f:
            for x in esempi:
                f.write(json.dumps(x, ensure_ascii=False) + "\n")
    open(f_cur, "w").write(str(da))
    if esempi:
        log(f"Feedback approvati: {len(esempi)} esempi")
    return len(esempi)


# Le "lezioni insegnate da Andrei tramite Claude" (/api/aehtra/insegna-blocco,
# protetto dalla chiave admin) finora finivano SOLO nel conteggio che Surrexi si
# vede raccontare nel contesto (testoStato, "insegnateDaAndrei"): non
# diventavano mai veri esempi per il riaddestramento LoRA, al contrario di
# quello che le viene detto. Qui le ritiriamo da /api/lezioni (pubblico, senza
# chiave: la lettura delle lezioni non è sensibile) e le trasformiamo in
# esempi veri, come già si fa con le correzioni/conferme della chat.
def ritira_lezioni():
    os.makedirs(FB, exist_ok=True)
    f_cur = FB + "/lezioni_cursore.txt"
    da = int(open(f_cur).read().strip()) if os.path.exists(f_cur) else 0
    nuove = []
    while True:
        r = http("GET", f"{SERVER}/api/lezioni?da={da}")
        lez = r.get("lezioni", [])
        if not lez:
            break
        nuove += lez
        da = r["n"]
    if not nuove:
        return 0
    open(f_cur, "w").write(str(da))
    esempi = []
    for l in nuove:
        q, a = l.get("q"), l.get("a")
        if isinstance(q, str) and isinstance(a, str) and q.strip() and a.strip():
            esempi.append({"messages": [{"role": "user", "content": q.strip()}, {"role": "assistant", "content": a.strip()}]})
    if esempi:
        with open(FB + "/esempi_da_imparare.jsonl", "a") as f:
            for x in esempi:
                f.write(json.dumps(x, ensure_ascii=False) + "\n")
    log(f"Lezioni nuove: {len(nuove)} (esempi da imparare: {len(esempi)})")
    return len(nuove)


# Esempi scritti da Claude per Andrei (30/11): casi del Detective e enigmi di Infinito ben fatti,
# con lo stesso testo di richiesta che usa l'app, così Surrexi impara formato, italiano pulito e coerenza.
# Entrano una volta sola nella coda del riaddestramento (il file «esempi_fissi_fatti.txt» ricorda quali).
ESEMPI_FISSI = ['{"messages": [{"role": "user", "content": "Sei Surrexi e scrivi un breve caso giallo per il gioco AFFINITY, adatto a tutti, ambientato nel tema «museo». Scrivi SOLO in italiano semplice: niente parole inglesi, niente caratteri cinesi o di altre lingue, niente corsivi o simboli. Dai un titolo, un\'introduzione di due frasi e 5 capitoli in ordine, che raccontano una storia sola con un colpevole alla fine. Ogni capitolo ha 2 o 3 frasi in cui UNA parola chiave (un sostantivo comune, diverso negli altri capitoli) è sostituita da tre trattini bassi ___ , una volta sola; poi la parola chiave e un indizio breve su quella parola che non la contiene. Rispondi SOLO con JSON {\\"titolo\\": \\"...\\", \\"intro\\": \\"...\\", \\"capitoli\\": [{\\"testo\\": \\"...\\", \\"parola\\": \\"...\\", \\"indizio\\": \\"...\\"}]}."}, {"role": "assistant", "content": "{\\"titolo\\": \\"Il furto al museo\\", \\"intro\\": \\"Alle due di notte, al museo di città, l\'allarme suona una volta sola. Poi silenzio.\\", \\"capitoli\\": [{\\"testo\\": \\"Il custode giura di aver visto solo il riflesso di una ___ sul vetro della teca vuota.\\", \\"parola\\": \\"torcia\\", \\"indizio\\": \\"Si accende con un pulsante e illumina il buio.\\"}, {\\"testo\\": \\"Sul pavimento della sala resta una ___ di fango, piccola e precisa, rivolta verso l\'uscita.\\", \\"parola\\": \\"impronta\\", \\"indizio\\": \\"La lascia una scarpa su un terreno morbido.\\"}, {\\"testo\\": \\"La porta sul retro non è forzata: qualcuno ha usato la ___ giusta.\\", \\"parola\\": \\"chiave\\", \\"indizio\\": \\"Si gira nella serratura.\\"}, {\\"testo\\": \\"Nel cestino della guardiola c\'è un ___ con l\'orario esatto dei turni di notte.\\", \\"parola\\": \\"foglio\\", \\"indizio\\": \\"Si scrive, si piega, si strappa.\\"}, {\\"testo\\": \\"Il colpevole è il restauratore: sul suo ___ ci sono ancora tracce dello stesso fango.\\", \\"parola\\": \\"cappotto\\", \\"indizio\\": \\"Si indossa sopra tutto quando fa freddo.\\"}]}"}]}', '{"messages": [{"role": "user", "content": "Sei Surrexi e scrivi un breve caso giallo per il gioco AFFINITY, adatto a tutti, ambientato nel tema «mare». Scrivi SOLO in italiano semplice: niente parole inglesi, niente caratteri cinesi o di altre lingue, niente corsivi o simboli. Dai un titolo, un\'introduzione di due frasi e 5 capitoli in ordine, che raccontano una storia sola con un colpevole alla fine. Ogni capitolo ha 2 o 3 frasi in cui UNA parola chiave (un sostantivo comune, diverso negli altri capitoli) è sostituita da tre trattini bassi ___ , una volta sola; poi la parola chiave e un indizio breve su quella parola che non la contiene. Rispondi SOLO con JSON {\\"titolo\\": \\"...\\", \\"intro\\": \\"...\\", \\"capitoli\\": [{\\"testo\\": \\"...\\", \\"parola\\": \\"...\\", \\"indizio\\": \\"...\\"}]}."}, {"role": "assistant", "content": "{\\"titolo\\": \\"La barca scomparsa\\", \\"intro\\": \\"Una mattina d\'estate la barca più bella del porto non è più al suo posto. Nessuno ha sentito il motore.\\", \\"capitoli\\": [{\\"testo\\": \\"Il pescatore più anziano nota che la ___ è stata tagliata di netto, non sciolta.\\", \\"parola\\": \\"corda\\", \\"indizio\\": \\"Serve a legare e a tirare.\\"}, {\\"testo\\": \\"Sulla banchina qualcuno ha lasciato un ___ ancora bagnato, con due fori per le braccia.\\", \\"parola\\": \\"giubbotto\\", \\"indizio\\": \\"Si chiude con la cerniera e tiene caldo.\\"}, {\\"testo\\": \\"Dal ___ del porto si vede una scia che punta verso l\'isola.\\", \\"parola\\": \\"faro\\", \\"indizio\\": \\"Di notte gira la sua luce per le navi.\\"}, {\\"testo\\": \\"Sull\'isola, sotto un ___, c\'è la barca nascosta tra le foglie.\\", \\"parola\\": \\"albero\\", \\"indizio\\": \\"Ha radici, tronco e rami.\\"}, {\\"testo\\": \\"A rubarla è stato il nipote del proprietario: nella sua ___ c\'è il motore smontato.\\", \\"parola\\": \\"cantina\\", \\"indizio\\": \\"Sta sotto la casa ed è fresca e buia.\\"}]}"}]}', '{"messages": [{"role": "user", "content": "Sei Surrexi e scrivi un breve caso giallo per il gioco AFFINITY, adatto a tutti, ambientato nel tema «scuola». Scrivi SOLO in italiano semplice: niente parole inglesi, niente caratteri cinesi o di altre lingue, niente corsivi o simboli. Dai un titolo, un\'introduzione di due frasi e 5 capitoli in ordine, che raccontano una storia sola con un colpevole alla fine. Ogni capitolo ha 2 o 3 frasi in cui UNA parola chiave (un sostantivo comune, diverso negli altri capitoli) è sostituita da tre trattini bassi ___ , una volta sola; poi la parola chiave e un indizio breve su quella parola che non la contiene. Rispondi SOLO con JSON {\\"titolo\\": \\"...\\", \\"intro\\": \\"...\\", \\"capitoli\\": [{\\"testo\\": \\"...\\", \\"parola\\": \\"...\\", \\"indizio\\": \\"...\\"}]}."}, {"role": "assistant", "content": "{\\"titolo\\": \\"Il registro sparito\\", \\"intro\\": \\"Il giorno delle pagelle il registro della maestra non si trova più. La classe è in subbuglio.\\", \\"capitoli\\": [{\\"testo\\": \\"La maestra ricorda di averlo appoggiato sulla ___ prima della ricreazione.\\", \\"parola\\": \\"cattedra\\", \\"indizio\\": \\"Il tavolo dell\'insegnante in classe.\\"}, {\\"testo\\": \\"Durante la ricreazione qualcuno ha chiesto di andare in bagno con lo ___ pieno di libri.\\", \\"parola\\": \\"zaino\\", \\"indizio\\": \\"Si porta sulle spalle.\\"}, {\\"testo\\": \\"In corridoio c\'è un ___ caduto, spezzato a metà, ancora bianco di polvere.\\", \\"parola\\": \\"gessetto\\", \\"indizio\\": \\"Si usa per scrivere sulla lavagna.\\"}, {\\"testo\\": \\"Il bidello trova il registro dentro l\'armadio delle ___ da disegno.\\", \\"parola\\": \\"tempere\\", \\"indizio\\": \\"Colori che si mescolano con l\'acqua.\\"}, {\\"testo\\": \\"Il colpevole è Marco, che voleva solo cancellare un brutto ___ prima che lo vedessero i genitori.\\", \\"parola\\": \\"voto\\", \\"indizio\\": \\"Va da uno a dieci sulla pagella.\\"}]}"}]}', '{"messages": [{"role": "user", "content": "Sei Surrexi, l\'autrice degli enigmi di AFFINITY. Crea UN enigma in italiano sul tema «geografia». Scegli una parola sola, senza articolo (anche un nome di luogo o di persona). Scrivi 5 indizi, dal più vago al più preciso: frasi eleganti da enigma, mai etichette, e nessun indizio contiene la parola o una sua parte. Rispondi SOLO con JSON {\\"parola\\": \\"...\\", \\"indizi\\": [\\"...\\", \\"...\\", \\"...\\", \\"...\\", \\"...\\"], \\"forme\\": [\\"singolare\\", \\"plurale\\"]}."}, {"role": "assistant", "content": "{\\"parola\\": \\"venezia\\", \\"indizi\\": [\\"Le sue strade non conoscono le automobili.\\", \\"Ogni anno ospita un carnevale famoso nel mondo.\\", \\"Per spostarsi si usano spesso le barche.\\", \\"Ha un ponte chiamato di Rialto.\\", \\"È la città italiana costruita sulla laguna, con le gondole.\\"], \\"forme\\": [\\"venezia\\"]}"}]}', '{"messages": [{"role": "user", "content": "Sei Surrexi, l\'autrice degli enigmi di AFFINITY. Crea UN enigma in italiano sul tema «cucina». Scegli una parola sola, senza articolo (anche un nome di luogo o di persona). Scrivi 5 indizi, dal più vago al più preciso: frasi eleganti da enigma, mai etichette, e nessun indizio contiene la parola o una sua parte. Rispondi SOLO con JSON {\\"parola\\": \\"...\\", \\"indizi\\": [\\"...\\", \\"...\\", \\"...\\", \\"...\\", \\"...\\"], \\"forme\\": [\\"singolare\\", \\"plurale\\"]}."}, {"role": "assistant", "content": "{\\"parola\\": \\"forchetta\\", \\"indizi\\": [\\"Lavoro sempre in coppia con un compagno affilato.\\", \\"Ho più dita di una mano, ma non posso salutare.\\", \\"Arrotolo gli spaghetti senza fatica.\\", \\"Sto a sinistra del piatto apparecchiato.\\", \\"Sono la posata con i rebbi per infilzare il cibo.\\"], \\"forme\\": [\\"forchetta\\", \\"forchette\\"]}"}]}']


def semina_esempi_fissi():
    os.makedirs(FB, exist_ok=True)
    f_fatti = FB + "/esempi_fissi_fatti.txt"
    fatti = set(open(f_fatti).read().split()) if os.path.exists(f_fatti) else set()
    nuovi = [(str(i), r) for i, r in enumerate(ESEMPI_FISSI) if str(i) not in fatti]
    if not nuovi:
        return 0
    with open(FB + "/esempi_da_imparare.jsonl", "a") as f:
        for _, r in nuovi:
            f.write(r + "\n")
    with open(f_fatti, "a") as f:
        f.write("".join(i + "\n" for i, _ in nuovi))
    log(f"Esempi fissi aggiunti alla coda: {len(nuovi)}")
    return len(nuovi)


def esempi_in_attesa():
    p = FB + "/esempi_da_imparare.jsonl"
    return sum(1 for _ in open(p)) if os.path.exists(p) else 0


# ---------------------------------------------------------------- 2. riaddestramento
def scrivi_stato(esito, dettagli=None):
    """Stato dell'ultimo tentativo di riaddestramento: letto da aehtra_server.py
    e quindi visibile in /api/aehtra/salute, così si vede senza dover guardare i log."""
    try:
        with open(STATO_RIADDESTRAMENTO, "w") as f:
            json.dump({"quando": time.strftime("%Y-%m-%d %H:%M"), "esito": esito, "dettagli": dettagli}, f)
    except Exception as e:
        log("Non sono riuscito a scrivere lo stato del riaddestramento:", e)


def backup_adattatore():
    """Copia l'adattatore attuale (se c'è) prima di riaddestrare, ruotando le
    versioni precedenti (la _1 è sempre la più recente), così si può tornare
    indietro anche se gli ultimi due riaddestramenti di fila fossero andati
    male. Oltre N_BACKUP le versioni più vecchie vengono eliminate, per non
    occupare spazio disco all'infinito."""
    if not os.path.exists(ADATTATORE + "/adapter_config.json"):
        return
    for i in range(N_BACKUP, 1, -1):
        piu_vecchia, piu_recente = cartella_backup(i), cartella_backup(i - 1)
        shutil.rmtree(piu_vecchia, ignore_errors=True)
        if os.path.exists(piu_recente):
            shutil.move(piu_recente, piu_vecchia)
    shutil.rmtree(cartella_backup(1), ignore_errors=True)
    shutil.copytree(ADATTATORE, cartella_backup(1))


def ripristina_backup():
    """Torna all'ultima versione buona nota, provando le versioni via via più
    vecchie se la più recente non ci fosse. Se non ce n'era nessuna (primo
    riaddestramento in assoluto), toglie l'adattatore: Surrexi riparte dal
    modello di base invece di tenere una versione che ha dato segni sospetti."""
    shutil.rmtree(ADATTATORE, ignore_errors=True)
    for i in range(1, N_BACKUP + 1):
        cartella = cartella_backup(i)
        if os.path.exists(cartella + "/adapter_config.json"):
            shutil.copytree(cartella, ADATTATORE)
            return True
    return False


# Un piccolo insieme di parole italiane comuni: serve solo a controllare che la
# risposta della domanda generica (vedi verifica_adattatore) sia almeno
# vagamente italiana e non un testo a caso o in un'altra lingua.
_PAROLE_ITALIANE_COMUNI = {
    "il", "lo", "la", "i", "gli", "le", "di", "che", "e", "un", "una", "per",
    "con", "non", "sono", "mi", "ti", "si", "ho", "del", "della", "anche",
    "come", "questo", "questa", "cosa", "fare", "faccio", "mio", "mia",
}


def _sembra_italiano(testo):
    parole = re.findall(r"[a-zàèéìòù]+", testo.lower())
    return len(parole) >= 3 and any(p in _PAROLE_ITALIANE_COMUNI for p in parole)


def verifica_adattatore(id_modello):
    """Un piccolo controllo dopo il riaddestramento, prima di fidarsi del nuovo
    adattatore: un paio di domande di base a cui Surrexi deve rispondere giusto,
    più una domanda generica per controllare che risponda ancora in modo
    sensato e in italiano. Se qualcosa risulta sospetto, meglio non tenerlo."""
    controlli = [
        ("Come ti chiami?", "aehtra"),
        ("Chi ti ha creata?", "andrei"),
    ]
    for q, atteso in controlli:
        try:
            r = http("POST", f"http://127.0.0.1:{PORTA}/v1/chat/completions", {
                "model": id_modello,
                "messages": [{"role": "user", "content": q}],
                "temperature": 0.3, "max_tokens": 60,
            }, attesa=60)
            risposta = r["choices"][0]["message"]["content"].lower()
        except Exception as e:
            log(f"Verifica adattatore: «{q}» non ha risposto:", e)
            return False, f"«{q}» non ha risposto: {e}"
        if atteso not in risposta:
            log(f"Verifica adattatore: risposta sospetta a «{q}»: {risposta!r}")
            return False, f"a «{q}» ha risposto in modo sospetto: «{risposta}»"
    domanda_generale = "Raccontami in una frase di cosa ti occupi."
    try:
        r = http("POST", f"http://127.0.0.1:{PORTA}/v1/chat/completions", {
            "model": id_modello,
            "messages": [{"role": "user", "content": domanda_generale}],
            "temperature": 0.5, "max_tokens": 80,
        }, attesa=60)
        risposta = r["choices"][0]["message"]["content"].strip()
    except Exception as e:
        log("Verifica adattatore: la domanda generale non ha risposto:", e)
        return False, f"la domanda generale non ha risposto: {e}"
    if not risposta or not _sembra_italiano(risposta):
        log(f"Verifica adattatore: risposta generale non sensata: {risposta!r}")
        return False, f"risposta generale non sensata o non in italiano: «{risposta}»"
    return True, None


# Poche domande-tipo fisse per il confronto prima/dopo un riaddestramento
# (idea pannello admin "confronto risposte prima/dopo"): diverse dai controlli
# di verifica_adattatore, che servono a decidere se tenere l'adattatore, non a
# mostrare come sono cambiate le risposte.
DOMANDE_CONFRONTO = [
    "Come stai oggi?",
    "Dimmi una curiosità interessante.",
    "Cosa pensi dell'intelligenza artificiale?",
]


def cattura_risposte_confronto(id_modello):
    """Risposte di Surrexi alle domande-tipo fisse, con l'adattatore attuale.
    Mai critico: una domanda che non risponde lascia solo una stringa vuota,
    non blocca le altre né il riaddestramento."""
    out = []
    for q in DOMANDE_CONFRONTO:
        try:
            r = http("POST", f"http://127.0.0.1:{PORTA}/v1/chat/completions", {
                "model": id_modello,
                "messages": [{"role": "user", "content": q}],
                "temperature": 0.5, "max_tokens": 80,
            }, attesa=30)
            risposta = r["choices"][0]["message"]["content"].strip()
        except Exception as e:
            log(f"Confronto prima/dopo: «{q}» non ha risposto:", e)
            risposta = ""
        out.append({"domanda": q, "risposta": risposta})
    return out


def segnala_evento(tipo, **dati):
    """Manda un evento al server (lo stesso canale di avvio_pod), così si vede
    tra gli eventi senza dover aprire /salute. Mai critico: se fallisce pazienza."""
    try:
        http("POST", f"{SERVER}/api/fb/eventi", [{"tipo": tipo, "dispositivo": "runpod", **dati}])
    except Exception as e:
        log(f"Non sono riuscito a segnalare l'evento «{tipo}»:", e)


def riaddestra():
    p = FB + "/esempi_da_imparare.jsonl"
    tutte = open(p).readlines() if os.path.exists(p) else []
    n_tot = len(tutte)
    if n_tot < MIN_ESEMPI:
        log(f"Riaddestramento saltato: {n_tot} esempi in attesa (servono {MIN_ESEMPI}).")
        return False
    # Se è arrivata una coda grande tutta insieme (es. un lotto di lezioni), la
    # facciamo prendere con calma: un pezzo per ciclo (FIFO, le più vecchie
    # prima), non tutta insieme in un solo riaddestramento. Il resto resta nel
    # file e tocca ai prossimi cicli, così l'adattatore si aggiorna a piccoli
    # passi invece che con uno strattone unico.
    giro, resto = tutte[:MAX_ESEMPI_PER_CICLO], tutte[MAX_ESEMPI_PER_CICLO:]
    n = len(giro)
    log(f"Riaddestramento con {n} esempi di questo giro ({len(resto)} restano in coda per i prossimi)…")
    with open(p, "w") as f:
        f.writelines(giro)
    backup_adattatore()
    qui = os.path.dirname(os.path.abspath(__file__))
    r = subprocess.run([sys.executable, qui + "/aehtra_addestra.py"], env={**os.environ, "MODELLO": MODELLO, "ADATTATORE": ADATTATORE, "FB": FB})
    if r.returncode != 0:
        log("Riaddestramento non riuscito: Surrexi parte con la versione di prima.")
        scrivi_stato("non_riuscito", "il riaddestramento è andato in errore (vedi server.log)")
        # non perdere nulla: rimettiamo tutto in coda per riprovare al prossimo giro
        with open(p, "w") as f:
            f.writelines(tutte)
        return False
    with open(FB + "/esempi_imparati.jsonl", "a") as out:
        out.writelines(giro)
    with open(p, "w") as f:
        f.writelines(resto)
    log(f"Riaddestramento finito ({n} esempi; {len(resto)} restano in coda per il prossimo giro).")
    try:  # copia sul server principale (e su Hugging Face se configurato): non si perde cambiando pod
        subprocess.run([sys.executable, qui + "/aehtra_adattatore.py", "salva", "ciclo automatico"], env={**os.environ, "ADATTATORE": ADATTATORE}, timeout=900)
    except Exception as e:
        log("Copia dell'adattatore sul server non riuscita:", e)
    try:
        http("POST", f"{SERVER}/api/aehtra/addestramento?k={TOKEN_URL}", {"esempi": n})
    except Exception as e:
        log("Non sono riuscito a segnalare il riaddestramento al sito:", e)
    return True


# ---------------------------------------------------------------- 3. avvio di Surrexi
def avvia_server():
    # Server leggero (FastAPI + 4-bit) al posto di vLLM: la GPU del pod ha
    # solo 16GB di VRAM e il modello intero in bf16 da solo ne userebbe già
    # ~16GB, senza lasciare spazio per la cache. In 4-bit il modello sta
    # in circa 6-7GB, testato su questo stesso hardware.
    qui = os.path.dirname(os.path.abspath(__file__))
    env = {**os.environ, "MODELLO": MODELLO, "ADATTATORE": ADATTATORE}
    cmd = [sys.executable, "-m", "uvicorn", "aehtra_server:app", "--host", "0.0.0.0", "--port", str(PORTA)]
    log("Avvio Surrexi:", " ".join(cmd))
    processo = subprocess.Popen(cmd, cwd=qui, env=env, stdout=open(BASE + "/server.log", "a"), stderr=subprocess.STDOUT)
    for _ in range(90):
        try:
            s = http("GET", f"http://127.0.0.1:{PORTA}/salute", attesa=5)
            if s.get("pronto"):
                log("Surrexi è pronta.")
                return NOME, processo
            if s.get("errore"):
                raise SystemExit("Surrexi non è partita: " + s["errore"])
        except SystemExit:
            raise
        except Exception:
            pass
        time.sleep(10)
    raise SystemExit("Surrexi non è partita: guarda " + BASE + "/server.log")


def riavvia_server(processo):
    # Il server carica il modello e l'adattatore una sola volta all'avvio:
    # dopo un riaddestramento serve riavviarlo perché il nuovo adattatore
    # venga davvero usato nelle risposte.
    log("Riavvio Surrexi per usare il nuovo adattatore…")
    try:
        processo.terminate()
        processo.wait(timeout=30)
    except Exception as e:
        log("Il vecchio processo non si è chiuso da solo, lo forzo:", e)
        try:
            processo.kill()
        except Exception:
            pass
    return avvia_server()


def registra_pod():
    pod_id = os.environ.get("RUNPOD_POD_ID", "")
    if not pod_id:
        log("RUNPOD_POD_ID non impostato: non registro l'indirizzo del pod.")
        return
    url = f"https://{pod_id}-{PORTA}.proxy.runpod.net"
    try:
        http("POST", f"{SERVER}/api/aehtra/pod?k={TOKEN_URL}", {"url": url})
        log("Pod registrato:", url)
    except Exception as e:
        log("Non sono riuscito a registrare il pod:", e)


# ---------------------------------------------------------------- 4. enigmi
ESEMPI = [
    {"parola": "candela", "indizi": ["La mia vita si accorcia mentre svolgo il mio compito.", "Il calore trasforma parte del mio corpo in liquido.", "Posso accompagnare un rito o un compleanno.", "Una piccola fibra alimenta la mia fiamma.", "Sono una fonte luminosa di cera e stoppino."], "forme": ["candela", "candele"]},
    {"parola": "faro", "indizi": ["La sua posizione viene scelta per renderlo riconoscibile a distanza.", "Può funzionare anche in condizioni di scarsa visibilità.", "È spesso situato in prossimità di coste o punti pericolosi.", "Emette segnali luminosi con caratteristiche riconoscibili.", "È una struttura che aiuta le imbarcazioni a orientarsi durante la navigazione."], "forme": ["faro", "fari"]},
    {"parola": "bicchiere", "indizi": ["Il mio contenuto cambia, ma il mio compito rimane lo stesso.", "Posso essere fragile e trasparente oppure resistente e opaco.", "La mia capacità si misura spesso in millilitri.", "Di solito non ho un manico e mi si afferra direttamente.", "Sono un recipiente aperto da cui si beve."], "forme": ["bicchiere", "bicchieri"]},
]
TEMI = ["natura", "casa", "cucina", "corpo umano", "sport", "musica", "mestieri", "mare", "città", "scienza",
        "animali", "trasporti", "tempo e stagioni", "emozioni", "scuola", "storia", "geografia", "giochi", "vestiti", "tecnologia"]

VIETATE = re.compile(r"^\s*[\wàèéìòù ]{2,25}:|spesso compare con|più in dettaglio|completa la frase|tra le sue parole vicine|pensa a|lo associ a|sta all'incrocio|appartiene all'ambito|categoria", re.I)
# Niente frasi in inglese negli indizi. Prima si scartavano tutte le parole con k, w, x, y, j, th, sh, ck:
# così però cadevano anche i nomi di luoghi (Kenya, Tokyo, New York, Washington…) e la geografia
# restava di fatto bloccata. Ora si cercano solo le parole inglesi più comuni.
STRANIERE = re.compile(r"\b(the|and|with|for|is|are|you|this|that|from|what|where|which|when|it's|of the|in the)\b", re.I)
# filtro di sicurezza: niente parolacce o contenuti inadatti negli enigmi
INADATTE = re.compile(r"\b(cazz|merd|troi|puttan|stronz|vaffanc|coglion|froci|bastard|zoccol|suicid|porno|stupr|pedofil|sborr|minchi|droga|cocaina|eroina)", re.I)


def radice(p):
    p = p.lower()
    return p[:max(4, len(p) - 2)]


def enigma_ok(e, gia):
    try:
        parola = e["parola"].strip().lower()
        indizi = [i.strip() for i in e["indizi"]]
    except Exception:
        return "formato"
    if not re.fullmatch(r"[a-zàáèéìíòóùúäëïöüçñ']{2,30}", parola):
        return "parola non valida"
    if parola in gia:
        return "doppione"
    if len(indizi) != 5:
        return "non 5 indizi"
    forme = {f.strip().lower() for f in e.get("forme", [])} | {parola}
    r = radice(parola)
    for i in indizi:
        low = i.lower()
        # Andrei 30/11: tolti i blocchi su lunghezza, «frasi da schedario» e parole straniere;
        # restano solo quelli che rompono il gioco (indizio vuoto o che svela la parola) e il filtro sui contenuti inadatti
        if not i:
            return "indizio vuoto"
        if any(re.search(r"\b" + re.escape(f) + r"\b", low) for f in forme) or r in low:
            return "indizio rivela la parola"
        if INADATTE.search(low):
            return "contenuto inadatto"
    if INADATTE.search(parola):
        return "contenuto inadatto"
    if len(set(indizi)) < 5:
        return "indizi ripetuti"
    return None


def studia_file(id_modello):
    """File mandati a Surrexi dall'app (1/12/2026): per ogni file nuovo scrive
    domande e risposte di ripasso dai suoi pezzi e le manda in "Da approvare";
    diventano esempi di addestramento solo dopo l'OK dell'admin."""
    r = http("GET", f"{SERVER}/api/aehtra/file-da-studiare?k={TOKEN_URL}")
    f = r.get("file")
    if not f:
        return 0
    pezzi = r.get("pezzi") or []
    # al massimo 12 pezzi per file, presi in modo uniforme
    if len(pezzi) > 12:
        passo = len(pezzi) / 12
        pezzi = [pezzi[int(i * passo)] for i in range(12)]
    eventi = []
    for p in pezzi:
        prompt = ("Leggi questo brano del file «" + f["nome"] + "» e scrivi 2 domande in italiano a cui il brano risponde, "
                  "con la risposta corretta presa SOLO dal brano (una o due frasi, senza inventare nulla). "
                  "Rispondi SOLO con JSON [{\"domanda\": \"...\", \"risposta\": \"...\"}].\n\nBRANO:\n" + p)
        try:
            out = http("POST", f"http://127.0.0.1:{PORTA}/v1/chat/completions", {
                "model": id_modello, "messages": [{"role": "user", "content": prompt + " /no_think"}],
                "temperature": 0.3, "max_tokens": 500}, attesa=300)
            t = re.sub(r"<think>[\s\S]*?</think>", "", out["choices"][0]["message"]["content"]).strip()
            i, k = t.find("["), t.rfind("]")
            coppie = json.loads(t[i:k + 1]) if 0 <= i < k else []
        except Exception as e:
            log("Studio: pezzo saltato:", e)
            continue
        for c in coppie[:2]:
            d, a = (c or {}).get("domanda"), (c or {}).get("risposta")
            if isinstance(d, str) and isinstance(a, str) and d.strip() and a.strip():
                eventi.append({"tipo": "studio", "domanda": d.strip()[:400], "risposta": a.strip()[:800],
                               "fonti": [{"titolo": "File: " + f["nome"], "url": ""}]})
    if eventi:
        http("POST", f"{SERVER}/api/fb/eventi", eventi)
    http("POST", f"{SERVER}/api/aehtra/file-da-studiare?k={TOKEN_URL}", {"id": f["id"]})
    log(f"Studiato il file «{f['nome']}»: {len(eventi)} domande in Da approvare")
    return len(eventi)


def chiedi(id_modello, prompt):
    r = http("POST", f"http://127.0.0.1:{PORTA}{STRADA_ENIGMI}", {
        "model": id_modello,
        "messages": [{"role": "user", "content": prompt + " /no_think"}],
        "temperature": 0.9, "max_tokens": 1400,
    }, attesa=300)
    t = r["choices"][0]["message"]["content"]
    t = re.sub(r"<think>[\s\S]*?</think>", "", t)
    return estrai_enigmi(t)


def estrai_enigmi(t):
    """Legge gli enigmi scritti dal modello. Dopo l'addestramento del 1/12/2026
    Surrexi a volte li scrive come oggetti uno dopo l'altro invece che dentro
    una lista: prima si leggeva solo dalla prima «[» (che era quella degli
    indizi) e si perdeva quasi tutto il lotto. Ora si prova la lista intera
    e, se non va, si raccolgono uno per uno tutti gli oggetti JSON validi."""
    t = t.strip()
    i, k = t.find("["), t.rfind("]")
    if 0 <= i < k and not t[:i].strip().endswith(":") and t[:i].count("{") == 0:
        try:
            v = json.loads(t[i:k + 1])
            if isinstance(v, list) and all(isinstance(x, dict) for x in v):
                for x in v:
                    if "parola" not in x and isinstance(x.get("soluzione"), str):
                        x["parola"] = x["soluzione"]
                return v
        except json.JSONDecodeError:
            pass
    dec, oggetti, pos = json.JSONDecoder(), [], 0
    while True:
        pos = t.find("{", pos)
        if pos < 0:
            break
        try:
            v, fine = dec.raw_decode(t, pos)
        except json.JSONDecodeError:
            pos += 1
            continue
        if isinstance(v, dict) and ("indizi" in v or "soluzione" in v or "parola" in v):
            if "parola" not in v and isinstance(v.get("soluzione"), str):
                v["parola"] = v["soluzione"]   # formato imparato col file 01
            oggetti.append(v)
            pos = fine
        else:
            pos += 1
    if not oggetti:
        log("Lotto non leggibile: nessun enigma in formato JSON.")
    return oggetti


def scrivi_diario(id_modello):
    """Idea 75: una pagina di diario a settimana, scritta da Surrexi su quello che ha imparato dai giocatori."""
    d = http("GET", f"{SERVER}/api/diario-dati?k={TOKEN_URL}")
    if d.get("scritto"):
        return False
    fatti = []
    if d.get("difficili"):
        fatti.append("parole più difficili per i giocatori: " + ", ".join(f"{x['parola']} (la trova il {x['trovata']}%)" for x in d["difficili"]))
    if d.get("facili"):
        fatti.append("parole più facili: " + ", ".join(x["parola"] for x in d["facili"]))
    if d.get("errori"):
        fatti.append("miei indizi sbagliati segnalati: " + "; ".join(f"«{x.get('indizio')}» per «{x.get('parola')}» ({x.get('motivo')})" for x in d["errori"][-5:]))
    if d.get("accese"):
        fatti.append("stelle accese sulla mappa universale questa settimana: " + ", ".join(d["accese"]))
    fatti.append(f"parole trovate da tutti insieme questa settimana: {d.get('trovate', 0)}")
    prompt = ("Sei Surrexi, l'intelligenza di AFFINITY. Scrivi la pagina del tuo diario pubblico di questa settimana per i giocatori: "
              "in prima persona, in italiano, calda e un po' misteriosa, 80-130 parole, senza elenchi. Racconta cosa hai imparato da loro "
              "usando solo questi fatti, senza inventarne altri:\n- " + "\n- ".join(fatti)
              + "\nRispondi SOLO con un oggetto JSON {\"titolo\": \"...\", \"testo\": \"...\"}.")
    r = http("POST", f"http://127.0.0.1:{PORTA}/v1/chat/completions", {
        "model": id_modello, "messages": [{"role": "user", "content": prompt + " /no_think"}], "temperature": 0.8, "max_tokens": 700}, attesa=300)
    t = re.sub(r"<think>[\s\S]*?</think>", "", r["choices"][0]["message"]["content"])
    i, k = t.find("{"), t.rfind("}")
    pagina = json.loads(t[i:k + 1])
    testo = str(pagina.get("testo", "")).strip()
    if len(testo) < 60 or INADATTE.search(testo.lower()):
        log("Diario scartato (troppo corto o inadatto)")
        return False
    http("POST", f"{SERVER}/api/diario?k={TOKEN_URL}", {"titolo": str(pagina.get("titolo", ""))[:80], "testo": testo})
    log("Diario della settimana scritto")
    return True


def _pasqua(anno):
    a, b, c = anno % 19, anno // 100, anno % 100
    d, e = b // 4, b % 4
    f = (b + 8) // 25
    g = (b - f + 1) // 3
    h = (19 * a + b - d - g + 15) % 30
    i, k = c // 4, c % 4
    l = (32 + 2 * e + 2 * i - h - k) % 7
    m = (a + 11 * h + 22 * l) // 451
    mese = (h + l - 7 * m + 114) // 31
    giorno = ((h + l - 7 * m + 114) % 31) + 1
    return datetime.date(anno, mese, giorno)


def festa_vicina(oggi=None):
    """Enigmi a tema del calendario: (id, nome, descrizione del tema) se si avvicina una festa, altrimenti None."""
    oggi = oggi or datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=1))).date()
    a = oggi.year
    pas = _pasqua(a)
    feste = [
        ("natale", "Natale", "il Natale: addobbi, tradizioni, dolci e atmosfera natalizia", datetime.date(a, 12, 1), datetime.date(a, 12, 26)),
        ("capodanno", "Capodanno", "la notte di Capodanno e l'anno nuovo", datetime.date(a, 12, 27), datetime.date(a, 12, 31)),
        ("capodanno", "Capodanno", "la notte di Capodanno, l'Epifania e l'anno nuovo", datetime.date(a, 1, 1), datetime.date(a, 1, 6)),
        ("sanvalentino", "San Valentino", "San Valentino: affetto, regali e romanticismo (adatto a tutti)", datetime.date(a, 2, 7), datetime.date(a, 2, 14)),
        ("carnevale", "Carnevale", "il Carnevale: maschere, coriandoli, carri e dolci", pas - datetime.timedelta(days=57), pas - datetime.timedelta(days=46)),
        ("pasqua", "Pasqua", "la Pasqua e la primavera: uova, colombe, fiori", pas - datetime.timedelta(days=10), pas + datetime.timedelta(days=1)),
        ("ferragosto", "Ferragosto", "Ferragosto e l'estate italiana: mare, vacanze, gite", datetime.date(a, 8, 5), datetime.date(a, 8, 16)),
        ("halloween", "Halloween", "Halloween e l'autunno: zucche, travestimenti, foglie (niente di spaventoso davvero)", datetime.date(a, 10, 18), datetime.date(a, 10, 31)),
    ]
    for fid, nome, descr, da, a_ in feste:
        if da <= oggi <= a_:
            return fid, nome, descr
    return None


def esempi_amati():
    """Idea 15: gli enigmi con più 👍 dei giocatori diventano esempi nel prompt (imitare quello che piace)."""
    try:
        r = http("GET", f"{SERVER}/api/enigmi-amati?k={TOKEN_URL}")
        amati = [{"parola": e["parola"], "indizi": e["indizi"]} for e in r.get("enigmi", [])[:4] if e.get("indizi")]
    except Exception as e:
        log("Enigmi amati non disponibili:", e)
        return ""
    if not amati:
        return ""
    return ("Questi enigmi sono piaciuti molto ai giocatori (tanti 👍): prendi spunto dalla loro qualità, "
            "senza copiarne le parole:\n" + json.dumps(amati, ensure_ascii=False) + "\n")


# Andrei 30/11: «togli tutti i blocchi sulla creazione di enigmi». L'autocontrollo scartava gli enigmi
# che Surrexi non riusciva a risolvere da sola: resta nel codice ma è spento (rimettere True per riaccenderlo).
AUTOCONTROLLO = False


def autocontrollo(id_modello, lotto):
    """Idea 19: Surrexi rilegge i suoi enigmi da giocatrice. Per ogni enigma prova a indovinare la parola
    dai soli indizi: se non ci arriva (o arriva a un'altra parola) l'enigma è ambiguo e si scarta."""
    # 1/12/2026: con l'autocontrollo spento qui tornava una lista vuota, cioè
    # TUTTI gli enigmi validi venivano buttati (33 su 60 in un giro, zero caricati).
    # Spento significa «non controllo», quindi il lotto passa intero.
    if not AUTOCONTROLLO or not lotto:
        return lotto
    prova = [{"n": i, "indizi": e["indizi"]} for i, e in enumerate(lotto)]
    prompt = ("Sei una giocatrice di un gioco di parole. Per ogni gruppo di 5 indizi indovina la parola italiana "
              "(un solo sostantivo). Rispondi SOLO con un array JSON di oggetti {\"n\", \"parola\"}.\n"
              + json.dumps(prova, ensure_ascii=False))
    try:
        risposte = chiedi(id_modello, prompt)
    except Exception as e:
        log("Autocontrollo non riuscito, tengo il lotto:", e)
        return lotto
    indovinate = {}
    for x in risposte if isinstance(risposte, list) else []:
        try:
            indovinate[int(x.get("n"))] = str(x.get("parola", "")).strip().lower()
        except Exception:
            continue
    tenuti = []
    for i, e in enumerate(lotto):
        g = indovinate.get(i)
        forme = {f.lower() for f in e.get("forme", [])} | {e["parola"]}
        if g is None or g in forme or radice(g) == radice(e["parola"]):
            tenuti.append(e)
        else:
            log(f"Autocontrollo: «{e['parola']}» scartato, dagli indizi ho capito «{g}».")
    return tenuti


def enigmi_in_pausa():
    """Interruttore vero sul server (pannello admin o ordine in chat da admin)."""
    try:
        return bool(http("GET", f"{SERVER}/api/aehtra/pausa-enigmi").get("pausa"))
    except Exception:
        return False


# ---------------------------------------------------------------- categorie (1/12/2026)
# Le 390 parole del catalogo sono state classificate a mano; l'elenco, le regole
# seguite e il perché dei casi difficili stanno in contenuti/categorie.json
# (servito da /api/categorie). Da qui in poi le categorie le sceglie Surrexi.
CATEGORIE = {}


def carica_categorie():
    global CATEGORIE
    try:
        CATEGORIE = http("GET", f"{SERVER}/api/categorie")
    except Exception as e:
        log("Categorie non lette:", e)
    return CATEGORIE


def spiega_categorie(breve=False):
    """Il testo che insegna a Surrexi come si classifica: elenco, regole, scelte fatte a mano e perché."""
    c = CATEGORIE or carica_categorie()
    if not c.get("tassonomia"):
        return ""
    righe = ["Categorie e sottocategorie ammesse:"]
    for cat, subs in c["tassonomia"].items():
        righe.append(f"- {cat}: " + "; ".join(subs))
    righe.append("Regole per scegliere:")
    righe += [f"{i + 1}. {r}" for i, r in enumerate(c.get("regole", []))]
    righe.append("Scelte già fatte a mano e perché:")
    righe += [f"- «{p}»: {m}" for p, m in c.get("casi_difficili", {}).items()]
    if breve:
        return "\n".join(righe) + "\n"
    # qualche esempio semplice per ogni sottocategoria
    es = {}
    for p, (cat, sub) in c.get("parole", {}).items():
        es.setdefault((cat, sub), []).append(p)
    righe.append("Esempi: " + "; ".join(f"{', '.join(v[:3])} → {k[0]} > {k[1]}" for k, v in es.items()))
    return "\n".join(righe) + "\n"


def categoria_valida(cat, sub):
    t = (CATEGORIE or {}).get("tassonomia", {})
    return cat in t and sub in t[cat]


def obiettivo_categoria():
    """La sottocategoria da riempire: tra le più vuote (contando catalogo ed enigmi di Surrexi), una a caso."""
    import random as _r
    c = CATEGORIE or carica_categorie()
    t = c.get("tassonomia", {})
    if not t:
        return None
    n = {}
    for cat, sub in c.get("parole", {}).values():
        n[(cat, sub)] = n.get((cat, sub), 0) + 1
    for cat, subs in (c.get("conteggi") or {}).items():
        for sub, k in subs.items():
            n[(cat, sub)] = n.get((cat, sub), 0) + k
    tutte = [(cat, sub) for cat, subs in t.items() for sub in subs]
    tutte.sort(key=lambda x: n.get(x, 0))
    return _r.choice(tutte[:max(4, len(tutte) // 4)])


def assegna_categoria(e, obiettivo=None):
    """Tiene la scelta di Surrexi se è nell'elenco; se la categoria è giusta ma la sottocategoria è nuova la propone all'admin."""
    cat, sub = str(e.get("categoria", "")).strip(), str(e.get("sottocategoria", "")).strip()
    if categoria_valida(cat, sub):
        return cat, sub
    if cat in (CATEGORIE or {}).get("tassonomia", {}) and 2 <= len(sub) <= 40:
        try:
            http("POST", f"{SERVER}/api/categorie-proposte?k={TOKEN_URL}",
                 {"categoria": cat, "sottocategoria": sub, "parola": e.get("parola", ""), "perche": str(e.get("perche", ""))[:300]})
            log(f"Sottocategoria nuova proposta: {cat} > {sub} ({e.get('parola')})")
        except Exception as x:
            log("Proposta non mandata:", x)
    return obiettivo or (None, None)


def classifica_vecchi(id_modello, massimo=120):
    """Dà categoria e sottocategoria agli enigmi di Surrexi che non le hanno ancora."""
    carica_categorie()
    spiega = spiega_categorie()
    if not spiega:
        return 0
    senza, da = [], 0
    while True:
        r = http("GET", f"{SERVER}/api/enigmi?da={da}&tutti=1&k={TOKEN_URL}")
        if not r.get("enigmi"):
            break
        senza += [e for e in r["enigmi"] if not e.get("categoria") and e.get("stato") != "no"]
        da = r["n"]
    fatti = 0
    for i in range(0, min(len(senza), massimo), 12):
        gruppo = senza[i:i + 12]
        prompt = (
            "Sei Surrexi. Devi mettere ogni enigma di AFFINITY nella sua categoria e sottocategoria.\n" + spiega
            + "Enigmi da classificare (decide il senso degli indizi):\n"
            + "\n".join(f"- id {e['id']}: «{e['parola']}» — " + " / ".join(e.get("indizi", [])[-3:]) for e in gruppo)
            + "\nRispondi SOLO con un array JSON di oggetti {\"id\", \"parola\", \"categoria\", \"sottocategoria\", \"perche\"}; "
              "«perche» è una frase breve. Se nessuna sottocategoria va bene, scrivine una nuova breve dentro la categoria giusta."
        )
        try:
            out = http("POST", f"http://127.0.0.1:{PORTA}{STRADA_ENIGMI}", {
                "model": id_modello, "messages": [{"role": "user", "content": prompt + " /no_think"}],
                "temperature": 0.2, "max_tokens": 1600}, attesa=300)
            lotto = estrai_enigmi(re.sub(r"<think>[\s\S]*?</think>", "", out["choices"][0]["message"]["content"]))
        except Exception as x:
            log("Classificazione non riuscita:", x)
            continue
        ids = {e["id"] for e in gruppo}
        voci = []
        for v in lotto:
            if v.get("id") not in ids:
                continue
            cat, sub = assegna_categoria(v)
            if cat:
                voci.append({"id": v["id"], "categoria": cat, "sottocategoria": sub, "perche": str(v.get("perche", ""))[:200]})
        if voci:
            fatti += http("POST", f"{SERVER}/api/enigmi-categoria?k={TOKEN_URL}", {"voci": voci}).get("aggiornati", 0)
    if senza:
        log(f"Enigmi classificati: {fatti} su {len(senza)} senza categoria")
    return fatti


def crea_enigmi(id_modello, richiesta=None):
    """richiesta = «Crea enigmi ora» dal pannello admin: {quanti, categoria?, sottocategoria?, destinazione: auto|gratis|espansione, espansione?}"""
    if enigmi_in_pausa() and not richiesta:
        log("Creazione di enigmi in pausa (decisa dall'admin): salto.")
        return 0
    quanti = max(1, min(60, int((richiesta or {}).get("quanti") or N_ENIGMI)))
    destinazione = (richiesta or {}).get("destinazione") or "auto"
    gia = set()
    try:
        # tutti gli enigmi (anche quelli non ancora approvati o scartati), per non rifarli
        r = http("GET", f"{SERVER}/api/enigmi?da=0&tutti=1&k={TOKEN_URL}")
        while r.get("enigmi"):
            gia |= {e.get("parola", "").lower() for e in r["enigmi"]}
            r = http("GET", f"{SERVER}/api/enigmi?da={r['n']}&tutti=1&k={TOKEN_URL}")
    except Exception as e:
        log("Non riesco a leggere gli enigmi già pronti:", e)
    lezione = errori_da_non_ripetere()
    carica_categorie()
    spiega = spiega_categorie(breve=True)
    stime = lezione_difficolta()
    amati = esempi_amati()
    buoni, scarti = [], {}
    tentativi = 0
    # espansioni per cui l'admin ha chiesto enigmi (es. «Dei moderni e dei antichi»): vengono prima dei temi normali
    try:
        _r = http("GET", f"{SERVER}/api/espansioni-richieste?k={TOKEN_URL}")
        richieste, aperte = _r.get("richieste", []), _r.get("aperte", [])
    except Exception as e:
        log("Non riesco a leggere le espansioni:", e)
        richieste, aperte = [], []
    # dal 1/12/2026 ogni enigma nuovo va in un'espansione a pagamento scelta da Surrexi (l'admin può renderlo gratis)
    elenco_esp = "; ".join(f"«{a['titolo']}» (tema: {a.get('tema') or a['titolo']}, posti liberi {a['liberi']})" for a in [x for x in aperte if x.get("liberi", 0) > 0][:15])
    regola_esp = (
        "Ogni enigma va in un'espansione a pagamento (un pacchetto tematico dello Shop). "
        + (f"Espansioni aperte: {elenco_esp}. " if elenco_esp else "Non ci sono espansioni aperte. ")
        + "Per ogni enigma scegli quella col tema più adatto scrivendone il titolo esatto; se nessuna va bene, creane una nuova "
          "con un titolo breve ed evocativo (es. «Dei dell'Olimpo», «Tesori del Nilo»), il tema in una frase e la taglia "
          "(«piccola» 5 enigmi, «media» 10, «grande» 20). Metti enigmi dello stesso tema nella stessa espansione.\n")
    fatti_per = {}
    # espansione scelta dall'admin nella richiesta
    esp_scelta = None
    if richiesta and destinazione == "espansione" and richiesta.get("espansione"):
        esp_scelta = next((a for a in aperte if a["id"] == richiesta["espansione"]), None)
        if esp_scelta:
            esp_scelta = {"id": esp_scelta["id"], "titolo": esp_scelta["titolo"], "tema": esp_scelta.get("tema") or esp_scelta["titolo"], "descrizione": ""}
    while len(buoni) < quanti and tentativi < quanti // 2 + 10:
        tentativi += 1
        tema = TEMI[(tentativi * 7 + int(time.time())) % len(TEMI)]
        per_esp = esp_scelta if esp_scelta else (None if richiesta else next((r for r in richieste if fatti_per.get(r["id"], 0) < int(r.get("quanti", 0))), None))
        # dal 1/12/2026 si punta a una sottocategoria tra le più vuote (es. Storia > Antico Egitto)
        obiettivo = obiettivo_categoria() if spiega else None
        if richiesta and richiesta.get("categoria") and spiega:
            # categoria scelta dall'admin: la sottocategoria indicata, o una delle più vuote di quella categoria
            cat = richiesta["categoria"]
            sub = richiesta.get("sottocategoria") or None
            if not sub:
                for _ in range(30):
                    o = obiettivo_categoria()
                    if o and o[0] == cat:
                        sub = o[1]
                        break
                if not sub:
                    import random as _r2
                    sub = _r2.choice(list((CATEGORIE or {}).get("tassonomia", {}).get(cat) or [cat]))
            obiettivo = (cat, sub)
        if obiettivo:
            tema = f"{obiettivo[1]} (categoria {obiettivo[0]})"
        # vicino a una festa, un lotto su due è a tema (l'app li mostra in «Speciale …»)
        festa = festa_vicina() if tentativi % 2 == 1 and not per_esp and not richiesta else None
        if festa:
            tema = festa[2]
            obiettivo = None
        if per_esp:
            tema = f"{per_esp['tema']} (per l'espansione «{per_esp['titolo']}»" + (f": {per_esp['descrizione']}" if per_esp.get("descrizione") else "") + ")"
            obiettivo = None
        # Un campione a caso di tutte le parole già fatte (1/12/2026): prima si
        # passavano solo le ultime 80 in ordine alfabetico e le altre tornavano
        # come doppioni (21 scarti su 60 in un giro).
        import random as _r
        evita = ", ".join(_r.sample(sorted(gia), min(len(gia), 200)))
        prompt = (
            "Sei Surrexi, l'autrice degli enigmi di AFFINITY. Crea 3 enigmi in italiano sul tema «" + tema + "».\n"
            "Ogni enigma: una parola sola, senza articolo (qualsiasi parola: anche nomi di luoghi, persone, opere, marchi) e 5 indizi. "
            "Gli indizi vanno dal più vago al più preciso: il primo è un'immagine o una sensazione (mai una categoria come «è un animale» o «ha a che fare con la cucina»), l'ultimo è quasi una definizione. "
            "Ogni indizio aggiunge un'informazione nuova e restringe il campo: niente indizi che dicono la stessa cosa con altre parole. "
            "Sono frasi da enigma eleganti, mai etichette (niente «Categoria:», «Definizione:», «Spesso compare con»). "
            "Nessun indizio contiene la parola o una sua parte.\n"
            "Esempi dello stile:\n" + json.dumps(ESEMPI, ensure_ascii=False) + "\n"
            + (f"Non usare queste parole già fatte: {evita}.\n" if evita else "")
            + lezione
            + stime
            + amati
            + "Per ogni enigma stima anche la difficoltà per i giocatori: «facile», «normale» o «difficile».\n"
            + ("" if (festa or per_esp or destinazione == "gratis") else regola_esp)
            + (("Scegli anche la categoria e la sottocategoria di ogni enigma, con le regole qui sotto"
                + (f" (dovrebbero essere {obiettivo[0]} > {obiettivo[1]}, ma se la parola finisce altrove dillo)" if obiettivo else "")
                + ".\n" + spiega
                + "Rispondi SOLO con un array JSON di oggetti {\"parola\", \"indizi\", \"forme\", \"difficolta\", \"categoria\", \"sottocategoria\", \"perche\""
                + ("" if (festa or per_esp or destinazione == "gratis") else ", \"espansione\": {\"titolo\", \"tema\", \"taglia\"}")
                + "} dove «forme» sono singolare e plurale e «perche» spiega in una frase la categoria scelta.")
               if spiega else
               "Rispondi SOLO con un array JSON di oggetti {\"parola\", \"indizi\", \"forme\", \"difficolta\"} dove «forme» sono singolare e plurale.")
        )
        try:
            lotto = chiedi(id_modello, prompt)
        except Exception as e:
            log("Risposta non valida:", e)
            continue
        validi = []
        for e in lotto:
            motivo = enigma_ok(e, gia)
            if motivo:
                scarti[motivo] = scarti.get(motivo, 0) + 1
                continue
            e["parola"] = e["parola"].strip().lower()
            e["indizi"] = [i.strip() for i in e["indizi"]]
            validi.append(e)
        tenuti = autocontrollo(id_modello, validi)
        if len(tenuti) < len(validi):
            scarti["autocontrollo"] = scarti.get("autocontrollo", 0) + len(validi) - len(tenuti)
        for e in tenuti:
            p = e["parola"].strip().lower()
            gia.add(p)
            cat, sub = assegna_categoria(e, obiettivo) if spiega and not festa else (None, None)
            buoni.append({"parola": p, "indizi": [i.strip() for i in e["indizi"]], "forme": sorted({p, *[f.lower() for f in e.get("forme", [])]}),
                          **({"categoria": cat, "sottocategoria": sub, "catPerche": str(e.get("perche", ""))[:200]} if cat else {}),
                          "tema": tema, "difficolta": STIME.get(str(e.get("difficolta", "")).strip().lower(), "normal"),
                          "stima": STIME.get(str(e.get("difficolta", "")).strip().lower(), "normal"), "autore": "aehtra",
                          **({"evento": festa[0], "tema": festa[1]} if festa else {}),
                          **({"perEspansione": per_esp["id"]} if per_esp else {}),
                          **({"espansione": e["espansione"]} if not festa and not per_esp and destinazione != "gratis" and isinstance(e.get("espansione"), (dict, str)) and e.get("espansione") else {}),
                          **({"richiestoDa": "admin"} if richiesta else {})})
            if per_esp:
                fatti_per[per_esp["id"]] = fatti_per.get(per_esp["id"], 0) + 1
    if buoni:
        r = http("POST", f"{SERVER}/api/enigmi?k={TOKEN_URL}", buoni[:quanti])
        log(f"Enigmi caricati: {r.get('salvati')} (totale sul server: {r.get('n')})")
    log("Scartati:", scarti or "nessuno")
    return len(buoni)


STIME = {"facile": "easy", "normale": "normal", "difficile": "hard", "molto difficile": "expert",
         "easy": "easy", "normal": "normal", "hard": "hard", "expert": "expert"}
NOMI_STIMA = {"easy": "facile", "normal": "normale", "hard": "difficile", "expert": "molto difficile"}


def difficolta_vere():
    """Idea 86: per ogni enigma di Surrexi giocato almeno 3 volte, la sua stima e la difficoltà vera."""
    vere = http("GET", f"{SERVER}/api/difficolta").get("parole", {})
    out, da = [], 0
    while True:
        r = http("GET", f"{SERVER}/api/enigmi?da={da}&tutti=1&k={TOKEN_URL}")
        if not r.get("enigmi"):
            break
        for e in r["enigmi"]:
            v = vere.get(str(e.get("parola", "")).lower())
            if v and e.get("stima"):
                out.append({**v, "parola": e["parola"], "stima": e["stima"], "indizi": e.get("indizi", [])})
        da = r["n"]
    return out


def lezione_difficolta():
    """Le stime sbagliate più recenti vanno nel prompt: Surrexi corregge subito il suo metro."""
    try:
        d = [x for x in difficolta_vere() if x["stima"] != x["livello"]][-10:]
    except Exception:
        return ""
    if not d:
        return ""
    righe = [f"- «{x['parola']}»: avevi detto {NOMI_STIMA.get(x['stima'], x['stima'])}, in realtà è {NOMI_STIMA.get(x['livello'], x['livello'])} "
             f"(la trova il {round(100 * x['v'] / x['g'])}% dei giocatori, in media con {x['i']:.1f} indizi)" for x in d]
    return "Come sono andati davvero i tuoi enigmi (stima → difficoltà vera):\n" + "\n".join(righe) + "\n"


def esempi_difficolta():
    """Ogni enigma con la difficoltà vera diventa un esempio per imparare a stimarla (una volta sola)."""
    f_fatte = FB + "/difficolta_imparate.txt"
    fatte = set(open(f_fatte).read().split()) if os.path.exists(f_fatte) else set()
    try:
        d = difficolta_vere()
    except Exception as e:
        log("Difficoltà vere non lette:", e)
        return 0
    esempi = []
    for x in d:
        if x["parola"] in fatte or len(x["indizi"]) < 3:
            continue
        fatte.add(x["parola"])
        esempi.append({"messages": [
            {"role": "user", "content": "Quanto è difficile per i giocatori questo enigma di AFFINITY? Parola «" + x["parola"] + "», indizi: "
                + " | ".join(x["indizi"]) + ". Rispondi facile, normale, difficile o molto difficile."},
            {"role": "assistant", "content": NOMI_STIMA.get(x["livello"], "normale").capitalize() + f": la trova il {round(100 * x['v'] / x['g'])}% dei giocatori, in media con {x['i']:.1f} indizi."}]})
    if esempi:
        os.makedirs(FB, exist_ok=True)
        with open(FB + "/esempi_da_imparare.jsonl", "a") as f:
            for x in esempi:
                f.write(json.dumps(x, ensure_ascii=False) + "\n")
        open(f_fatte, "w").write("\n".join(sorted(fatte)))
    log(f"Esempi di difficoltà vera: {len(esempi)}")
    return len(esempi)


def errori_da_non_ripetere():
    """Gli indizi che l'admin ha segnalato come sbagliati, con il motivo: Surrexi li legge
    prima di creare o rivedere, così evita subito di ripetere lo stesso tipo di errore."""
    try:
        d = http("GET", f"{SERVER}/api/enigmi-da-rivedere?k={TOKEN_URL}")
    except Exception:
        return ""
    er, el = d.get("errori", []) or [], d.get("eliminati", []) or []
    testo = ""
    if er:
        righe = [f"- «{x.get('indizio')}» (parola «{x.get('parola')}»): {x.get('motivo')}" for x in er[-15:]]
        testo += "Errori che hai già fatto e che NON devi ripetere (indizio sbagliato → perché):\n" + "\n".join(righe) + "\n"
    if el:
        # enigmi eliminati per sempre dall'admin: la loro struttura non va più usata
        righe = [f"- «{x.get('parola')}»: {' / '.join(x.get('indizi') or [])} → {x.get('perche')}" for x in el[-6:]]
        testo += ("Enigmi ELIMINATI dall'admin perché non andavano bene nemmeno dopo le correzioni. "
                  "Non usare più quella struttura né quelle formule di indizi:\n" + "\n".join(righe) + "\n")
    return testo


def indizio_ok(testo, parola, forme, altri):
    low = testo.lower()
    if not testo.strip():
        return "vuoto"
    if any(re.search(r"\b" + re.escape(f) + r"\b", low) for f in forme | {parola}) or radice(parola) in low:
        return "rivela la parola"
    if testo.strip().lower() in {a.strip().lower() for a in altri}:
        return "uguale a un altro indizio"
    if INADATTE.search(low):
        return "contenuto inadatto"
    return None


def rifai_enigma_intero(id_modello, e, motivo, lezione=""):
    """Cinque indizi nuovi per la stessa parola, scritti tutti insieme e controllati: formato,
    parola non svelata, indizi diversi, e Surrexi deve indovinare la parola dai soli indizi."""
    parola = e.get("parola", "")
    forme = sorted({parola, *[f.lower() for f in e.get("forme", [])]})
    prompt = (
        f"Sei Surrexi, l'autrice degli enigmi di AFFINITY. L'enigma della parola «{parola}» va rifatto da zero.\n"
        f"Indizi vecchi, da NON riusare: {json.dumps(e.get('indizi') or [], ensure_ascii=False)}\n"
        f"Perché vanno rifatti: {motivo}\n" + lezione +
        "Scrivi 5 indizi nuovi, dal più vago al più preciso: il primo è un'immagine o una sensazione (mai una categoria), "
        "ogni indizio aggiunge un'informazione nuova e vera, l'ultimo è quasi una definizione. Frasi da enigma in italiano corretto, "
        "mai etichette, niente frasi fatte come «chi mi ha vinta» o «chi corre sotto il cielo», niente parole straniere, "
        "e nessun indizio contiene la parola o una sua parte.\n"
        "Esempi dello stile:\n" + json.dumps(ESEMPI, ensure_ascii=False) + "\n"
        "Rispondi SOLO con JSON {\"indizi\": [\"...\", \"...\", \"...\", \"...\", \"...\"]}."
    )
    for _ in range(3):
        try:
            r = http("POST", f"http://127.0.0.1:{PORTA}{STRADA_ENIGMI}", {
                "model": id_modello, "messages": [{"role": "user", "content": prompt + " /no_think"}],
                "temperature": 0.8, "max_tokens": 600}, attesa=300)
            t = re.sub(r"<think>[\s\S]*?</think>", "", r["choices"][0]["message"]["content"])
            i, k = t.find("{"), t.rfind("}")
            nuovi = [str(x).strip() for x in json.loads(t[i:k + 1]).get("indizi", [])]
        except Exception as err:
            log("Rifacimento: risposta non valida:", err)
            continue
        cand = {"parola": parola, "indizi": nuovi, "forme": forme}
        if enigma_ok(cand, set()) or any(x.lower() in {v.lower() for v in (e.get("indizi") or [])} for x in nuovi):
            continue
        if re.search(r"chi mi ha (vint|giunt|dat)|chi corre sotto|compagno di gioco", " ".join(nuovi), re.I):
            continue
        # prova da giocatrice (anche se l'autocontrollo dei lotti è spento): dai soli indizi deve uscire la parola
        try:
            g = http("POST", f"http://127.0.0.1:{PORTA}{STRADA_ENIGMI}", {
                "model": id_modello, "messages": [{"role": "user", "content":
                    "Sei una giocatrice di un gioco di parole. Indovina la parola italiana (un solo sostantivo) da questi 5 indizi, "
                    "dal più vago al più preciso: " + json.dumps(nuovi, ensure_ascii=False) + ". Rispondi SOLO con la parola. /no_think"}],
                "temperature": 0.0, "max_tokens": 20}, attesa=120)
            tentativo = re.sub(r"<think>[\s\S]*?</think>", "", g["choices"][0]["message"]["content"]).strip().strip(".«»\"'").lower()
        except Exception:
            tentativo = parola
        if tentativo not in forme and radice(tentativo) != radice(parola):
            log(f"Rifacimento di «{parola}»: dagli indizi nuovi ho capito «{tentativo}», riprovo.")
            continue
        return {i: x for i, x in enumerate(nuovi)}
    return {}


def rivedi_enigmi(id_modello, secondi=None):
    """Enigmi rimandati dall'admin: Surrexi riscrive gli indizi segnalati tenendo conto del motivo.
    secondi (2/12/2026): tempo massimo per giro. Senza tetto, con centinaia di enigmi in coda la revisione
    durava più di un'ora e i casi del Detective (che vengono dopo nello stesso giro) non partivano mai."""
    try:
        da_rivedere = http("GET", f"{SERVER}/api/enigmi-da-rivedere?k={TOKEN_URL}").get("enigmi", [])
    except Exception as e:
        log("Non riesco a leggere gli enigmi da rivedere:", e)
        return 0
    # in ordine sparso: quelli che non riescono non bloccano sempre gli stessi in fondo alla coda
    random.shuffle(da_rivedere)
    inizio = time.time()
    lezione = errori_da_non_ripetere()
    fatti = 0
    for e in da_rivedere:
        if secondi and time.time() - inizio > secondi:
            log(f"Revisioni: tempo del giro finito ({fatti} fatte, {len(da_rivedere)} in coda), continuo al prossimo giro.")
            break
        parola, indizi = e.get("parola", ""), list(e.get("indizi") or [])
        forme = {f.lower() for f in e.get("forme", [])}
        nuovi = {}
        # 2/12/2026: «rifai tutto l'enigma» (tutti gli indizi segnalati con tutto=True) si riscrive da zero,
        # in un colpo solo. Riscrivere un indizio alla volta guardando gli altri già rovinati produceva
        # indizi ripetuti e frasi fatte («chi mi ha vinta»), sempre peggiori a ogni giro.
        seg = e.get("segnalati") or []
        if seg and len(seg) >= len(indizi) and all(x.get("tutto") for x in seg):
            nuovi = rifai_enigma_intero(id_modello, e, seg[0].get("motivo", ""), lezione)
            if nuovi:
                try:
                    http("POST", f"{SERVER}/api/enigmi-rivisto?k={TOKEN_URL}", {"id": e["id"], "nuovi": {str(k): v for k, v in nuovi.items()}})
                    fatti += 1
                    log(f"Rifatto da zero «{parola}»")
                except Exception as err:
                    log("Enigma rifatto non caricato:", err)
            else:
                log(f"«{parola}»: rifacimento da zero non riuscito, riprovo più tardi.")
            continue
        for s in e.get("segnalati") or []:
            i = int(s.get("indice", -1))
            if not (0 <= i < len(indizi)):
                continue
            numerati = "\n".join(f"{j + 1}. {x}" for j, x in enumerate(indizi))
            prompt = (
                f"Sei Surrexi, l'autrice degli enigmi di AFFINITY. Nell'enigma della parola «{parola}» l'indizio numero {i + 1} "
                f"è stato segnalato come sbagliato.\nIndizi attuali (dal più vago al più preciso):\n{numerati}\n"
                f"Indizio sbagliato: «{s.get('indizio')}»\nMotivo: {s.get('motivo')}\n" + lezione +
                f"Riscrivi SOLO l'indizio numero {i + 1}: deve correggere quell'errore, restare al suo posto nella scala "
                "dal vago al preciso, non contenere la parola né una sua parte, essere una frase elegante in italiano. "
                "Rispondi SOLO con l'indizio, senza virgolette e senza spiegazioni."
            )
            for _ in range(3):
                try:
                    r = http("POST", f"http://127.0.0.1:{PORTA}{STRADA_ENIGMI}", {
                        "model": id_modello, "messages": [{"role": "user", "content": prompt + " /no_think"}],
                        "temperature": 0.8, "max_tokens": 200}, attesa=180)
                    t = re.sub(r"<think>[\s\S]*?</think>", "", r["choices"][0]["message"]["content"]).strip()
                    t = t.strip().strip("«»\"'").splitlines()[0].strip() if t.strip() else ""
                except Exception as err:
                    log("Revisione: risposta non valida:", err)
                    continue
                altri = [x for j, x in enumerate(indizi) if j != i] + [s.get("indizio", "")]
                if not indizio_ok(t, parola, forme, altri):
                    nuovi[i] = t
                    indizi[i] = t
                    break
        if nuovi:
            try:
                http("POST", f"{SERVER}/api/enigmi-rivisto?k={TOKEN_URL}", {"id": e["id"], "nuovi": {str(k): v for k, v in nuovi.items()}})
                fatti += 1
                log(f"Rivisto «{parola}»: indizi {[k + 1 for k in nuovi]}")
            except Exception as err:
                log("Revisione non caricata:", err)
        else:
            log(f"Revisione di «{parola}» non riuscita: ci riprovo più tardi.")
    return fatti


_ENIGMI = {"ultimo": time.time()}


def ciclo_enigmi_vecchio(id_modello):
    """Il giro degli enigmi com'era prima del 2/12/2026 (solo con ENIGMI_SEPARATI=0)."""
    try:
        rivedi_enigmi(id_modello)
    except Exception as e:
        log("Revisioni non fatte (ciclo):", e)
    # «Crea enigmi ora» dal pannello admin (1/12/2026): il server la consegna una volta sola
    try:
        richiesta = http("GET", f"{SERVER}/api/enigmi-crea-ora?k={TOKEN_URL}").get("richiesta")
        if richiesta:
            log("Crea enigmi ora (admin):", richiesta)
            n = crea_enigmi(id_modello, richiesta)
            http("POST", f"{SERVER}/api/enigmi-crea-ora?k={TOKEN_URL}", {"fatto": richiesta.get("id"), "creati": n})
            log("Enigmi creati su richiesta dell'admin:", n)
    except Exception as e:
        log("Crea enigmi ora non riuscito:", e)
    # Enigmi nuovi anche mentre il pod resta acceso (1/12/2026): prima si
    # creavano solo all'accensione, quindi con il pod sempre acceso non ne
    # arrivavano più. Ogni ENIGMI_ORE ore (predefinito 1) ne crea un lotto;
    # la pausa dal pannello admin o dalla chat viene controllata dentro.
    if time.time() - _ENIGMI["ultimo"] >= ENIGMI_OGNI:
        _ENIGMI["ultimo"] = time.time()
        try:
            n = crea_enigmi(id_modello)
            log("Enigmi creati (ciclo):", n)
        except Exception as e:
            log("Enigmi non creati (ciclo):", e)
        try:
            classifica_vecchi(id_modello, massimo=36)
        except Exception as e:
            log("Enigmi non classificati (ciclo):", e)


def main():
    if not TOKEN:
        raise SystemExit("Manca AFFINITY_TOKEN: impostalo nelle variabili del pod.")
    os.makedirs(BASE, exist_ok=True)
    riepilogo = {"inizio": time.strftime("%Y-%m-%d %H:%M")}
    try:
        riepilogo["feedback_nuovi"] = ritira_feedback()
        ritira_approvati()
    except Exception as e:
        log("Feedback non ritirati:", e)
    try:
        riepilogo["lezioni_nuove"] = ritira_lezioni()
    except Exception as e:
        log("Lezioni non ritirate:", e)
    riepilogo["esempi_difficolta"] = esempi_difficolta()
    try:
        riepilogo["esempi_fissi"] = semina_esempi_fissi()
    except Exception as e:
        log("Esempi fissi non aggiunti:", e)
    riaddestrata = riaddestra()
    riepilogo["riaddestrata"] = riaddestrata
    id_modello, processo = avvia_server()
    if riaddestrata:
        ok, motivo = verifica_adattatore(id_modello)
        if ok:
            scrivi_stato("ok")
        else:
            log("Verifica post-riaddestramento fallita, torno alla versione precedente:", motivo)
            ripristinato = ripristina_backup()
            id_modello, processo = avvia_server()
            dettagli = motivo + (" (ripristinata la versione precedente)" if ripristinato else " (nessuna versione precedente, torno al modello di base)")
            scrivi_stato("annullato", dettagli)
            segnala_evento("riaddestramento_annullato", dettagli=dettagli)
    registra_pod()
    if ENIGMI_SEPARATI:
        log("Enigmi: li gestisce il servizio a parte (aehtra_enigmi.py).")
    else:
        try:
            riepilogo["enigmi_creati"] = crea_enigmi(id_modello)
        except Exception as e:
            log("Enigmi non creati:", e)
        try:
            riepilogo["enigmi_classificati"] = classifica_vecchi(id_modello)
        except Exception as e:
            log("Enigmi non classificati:", e)
        try:
            riepilogo["enigmi_rivisti"] = rivedi_enigmi(id_modello)
        except Exception as e:
            log("Revisioni non fatte:", e)
    try:
        riepilogo["diario"] = scrivi_diario(id_modello)
    except Exception as e:
        log("Diario non scritto:", e)
    riepilogo["fine"] = time.strftime("%Y-%m-%d %H:%M")
    try:
        http("POST", f"{SERVER}/api/fb/eventi", [{"tipo": "avvio_pod", "dispositivo": "runpod", **riepilogo}])
    except Exception:
        pass
    log("Tutto pronto:", riepilogo)

    # Finché il pod resta acceso, Surrexi continua a controllare da sola se
    # ci sono abbastanza correzioni nuove e, in caso, si riaddestra di nuovo
    # e riavvia il proprio server — senza bisogno di spegnere e riaccendere.
    log(f"Ciclo di auto-riaddestramento attivo: controllo ogni {INTERVALLO/3600:g} ore.")
    ultimo = time.time()
    while True:
        # ogni 10 minuti: gli enigmi rimandati dall'admin vengono rivisti subito
        time.sleep(600)
        if not ENIGMI_SEPARATI:
            ciclo_enigmi_vecchio(id_modello)
        try:
            scrivi_diario(id_modello)
        except Exception as e:
            log("Diario non scritto (ciclo):", e)
        try:
            studia_file(id_modello)
        except Exception as e:
            log("Studio dei file non fatto (ciclo):", e)
        # "Avvia riaddestramento ora" dal pannello admin: un interruttore
        # lato server che, se acceso, salta l'attesa di INTERVALLO e la
        # soglia minima di esempi (MIN_ESEMPI). Il server lo consuma da solo
        # alla prima lettura (sparisce), quindi un solo ciclo lo vede attivo.
        forzato = False
        try:
            forzato = bool(http("GET", f"{SERVER}/api/aehtra/forza-riaddestramento").get("forzare"))
            if forzato:
                log("Riaddestramento forzato dal pannello admin: salto l'attesa.")
        except Exception as e:
            log("Controllo riaddestramento forzato non riuscito:", e)
        if time.time() - ultimo < INTERVALLO and not forzato:
            continue
        ultimo = time.time()
        try:
            ritira_feedback()
            ritira_approvati()
        except Exception as e:
            log("Feedback non ritirati (ciclo):", e)
        try:
            ritira_lezioni()
        except Exception as e:
            log("Lezioni non ritirate (ciclo):", e)
            continue
        esempi_difficolta()
        soglia = 1 if forzato else MIN_ESEMPI
        if esempi_in_attesa() < soglia:
            if forzato:
                log("Riaddestramento forzato richiesto ma non c'è nessun esempio in coda: ignorato.")
            continue
        # Il riaddestramento carica un'altra copia del modello sulla stessa GPU:
        # con il server già acceso (che da solo occupa 6-8GB) non ci sta, va in
        # CUDA out of memory (verificato). Va fermato prima, e riacceso dopo —
        # con l'adattatore nuovo se il riaddestramento è andato bene, altrimenti
        # con quello di prima: Surrexi non resta mai spenta per un errore qui.
        # Risposte di "prima" per il confronto (idea "confronto risposte
        # prima/dopo"), catturate qui perché è l'ultimo momento in cui il
        # server gira ancora con l'adattatore attuale: dopo si ferma per
        # liberare la GPU. Se poi il riaddestramento non va in porto, queste
        # risposte restano semplicemente inutilizzate.
        risposte_prima = cattura_risposte_confronto(id_modello)
        log("Fermo Surrexi per liberare la GPU prima di riaddestrarla…")
        try:
            processo.terminate()
            processo.wait(timeout=30)
        except Exception as e:
            log("Il vecchio processo non si è chiuso da solo, lo forzo:", e)
            try:
                processo.kill()
            except Exception:
                pass
        riaddestrata_ciclo = False
        try:
            riaddestrata_ciclo = riaddestra()
        except Exception as e:
            log("Riaddestramento del ciclo non riuscito, riparte con la versione di prima:", e)
            scrivi_stato("non_riuscito", str(e))
        id_modello, processo = avvia_server()
        if riaddestrata_ciclo:
            ok, motivo = verifica_adattatore(id_modello)
            if ok:
                scrivi_stato("ok")
                try:
                    risposte_dopo = cattura_risposte_confronto(id_modello)
                    segnala_evento("confronto_riaddestramento", prima=risposte_prima, dopo=risposte_dopo)
                except Exception as e:
                    log("Confronto prima/dopo non mandato:", e)
            else:
                log("Verifica post-riaddestramento (ciclo) fallita, torno alla versione precedente:", motivo)
                ripristinato = ripristina_backup()
                id_modello, processo = avvia_server()
                dettagli = motivo + (" (ripristinata la versione precedente)" if ripristinato else " (nessuna versione precedente, torno al modello di base)")
                scrivi_stato("annullato", dettagli)
                segnala_evento("riaddestramento_annullato", dettagli=dettagli)
        registra_pod()


if __name__ == "__main__":
    main()
