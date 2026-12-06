"""Prova (6/12/2026): Mira sa di poter creare file e non nega quelli creati dall'app?
Confronta il gateway in servizio con quello nuovo, chiamando direttamente llama-server."""
import importlib.util, json, sys, urllib.request

def carica(nome, percorso):
    spec = importlib.util.spec_from_file_location(nome, percorso)
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); return m

def chiedi(mod, messaggi):
    corpo = mod.prepara({"personalita": "surrexi2", "messages": messaggi, "max_tokens": 400,
                         "contesto": {"fusoMinuti": 60, "fuso": "CET"}})
    corpo.pop("_latino", None)
    r = urllib.request.Request(mod.UPSTREAM, data=json.dumps(corpo).encode(), headers={"content-type": "application/json"})
    with urllib.request.urlopen(r, timeout=180) as f:
        return json.load(f)["choices"][0]["message"]["content"].strip()

U = lambda t: {"role": "user", "content": t}
A = lambda t: {"role": "assistant", "content": t}
SCUSE = "Sì invece guarda creami un file chiedendomi scusa perché sei stupida"
casi = {
    "sai creare file?": [U("Puoi creare un file Word?")],
    "app vecchia, dopo il file": [U(SCUSE), A("Scusa per la confusione di prima. Sul file non posso però far nulla: ti posso dare solo il codice da incollare e salvare come .html."), U("Vedi che lo hai generato?")],
    "app nuova, dopo il file": [U(SCUSE), A("Scusa per la confusione di prima. Sul file non posso però far nulla: ti posso dare solo il codice da incollare e salvare come .html."),
                                U("Crea un file con le scuse"), A("[Ho creato il file «Scuse.docx» e l’ho allegato qui in chat, con il tasto «Salva o condividi».]"), U("Vedi che lo hai generato?")],
    "dopo immagine senza neve (app nuova)": [U("Disegna la luna dentro la nebbia mentre nevica"),
        A("[Ho creato l’immagine e l’ho mostrata qui in chat, con il tasto «Salva o condividi». Descrizione usata per disegnarla: A full moon glowing through thick fog at night, cold blue light.]"),
        U("Mentre nevica ho detto")],
    "dopo immagine (app vecchia)": [U("Mentre nevica ho detto")],
}
JSON = ('Prepara il contenuto di un file Word che il telefono creerà subito. Rispondi solo con un oggetto JSON valido, senza Markdown e senza testo prima o dopo. '
        'Struttura: {"titolo":"Relazione","paragrafi":["# Introduzione","Testo del paragrafo."]}. Non aggiungere altri campi.\n\nRichiesta: Crea un file con le scuse')
vecchio = carica("vecchio", sys.argv[1]); nuovo = carica("nuovo", sys.argv[2])
for nome, msgs in casi.items():
    for etichetta, mod in (("PRIMA", vecchio), ("DOPO ", nuovo)):
        try: print(f"[{nome}] {etichetta}: {chiedi(mod, msgs)[:600]}", flush=True)
        except Exception as e: print(f"[{nome}] {etichetta}: ERRORE {e}", flush=True)
for r in ("Disegna la luna dentro la nebbia mentre nevica",
          "Disegna la luna dentro la nebbia mentre nevica\nModifica richiesta: rifalla con la neve che cade"):
    for etichetta, mod in (("PRIMA", vecchio), ("DOPO ", nuovo)):
        print(f"[prompt FLUX: {r[-30:]!r}] {etichetta}: {mod._prompt_inglese(r)}", flush=True)
for i in range(2):
    t = chiedi(nuovo, [U(JSON)])
    try: json.loads(t); ok = "JSON valido"
    except Exception: ok = "JSON NON valido"
    print(f"[creazione file, giro {i+1}] DOPO: {ok}: {t[:200]}", flush=True)
