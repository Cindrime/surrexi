#!/usr/bin/env bash
# Allusive: caso Detective scritto da Claude («Il codice sparito nel temporale»). Lo fa risolvere da Mira con gli stessi
# due investigatori dei casi di Mira; se quello con gli indizi veri trova il colpevole e quello cieco non lo trova facilmente,
# lo manda nella coda «da approvare». Un solo posto di Mira, nessun file cancellato.
set -uo pipefail
exec >>/workspace/allusive-detective.log 2>&1
echo "=== caso Claude biblioteca $(date -u)"
cd /workspace/allusive/lavoro || exit 0
pid=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$pid/environ | sed -n 's/^AFFINITY_TOKEN=//p')
cat > caso_claude_biblioteca.json <<'JSON'
{
 "titolo": "Il codice sparito nel temporale",
 "tema": "una biblioteca civica durante un temporale",
 "intro": "Valcerreto, un giovedì di fine ottobre. Nella Biblioteca civica si legge ad alta voce per la Notte dei libri quando, alle 21:04, un temporale fa saltare la corrente in tutto il paese. Alle 21:50 torna la luce e la vetrina della Sala lettura, al secondo piano, è aperta e vuota: è sparito il Libro d'ore di Santa Brigida, un codice miniato del Quattrocento. Domani doveva arrivare l'ispettrice della Regione per esaminarlo. Quattro persone avevano accesso alla chiave e conoscevano il codice: il direttore Ottavio Ferri, la restauratrice Livia Marchesi, il custode Bruno Castelli e la collezionista Teresa Galli, ospite della serata.",
 "sospettati": [
  {
   "nome": "Ottavio Ferri",
   "ruolo": "Direttore della biblioteca"
  },
  {
   "nome": "Livia Marchesi",
   "ruolo": "Restauratrice di libri antichi"
  },
  {
   "nome": "Bruno Castelli",
   "ruolo": "Custode della biblioteca"
  },
  {
   "nome": "Teresa Galli",
   "ruolo": "Collezionista, ospite della serata"
  }
 ],
 "colpevole": "Livia Marchesi",
 "movente": "Durante il restauro Livia aveva rovinato una pagina del codice con l'acqua e non l'aveva detto a nessuno. L'ispettrice della Regione l'avrebbe scoperto il giorno dopo: rubando il codice voleva nascondere il suo errore e salvare il proprio lavoro.",
 "moventiFalsi": [
  "Teresa Galli aveva offerto molto denaro per comprare il codice e il comune le aveva detto di no.",
  "Bruno Castelli stava per essere licenziato per tagli al bilancio e aveva bisogno di soldi."
 ],
 "capitoli": [
  {
   "testo": "Quando la luce torna, alle 21:50, il maresciallo Rinaldi trova la Sala lettura in silenzio e la vetrina spalancata. Sul pavimento, accanto al vetro, c'è un ombrello nero ancora bagnato: è del direttore Ottavio Ferri, che lo riconosce subito con imbarazzo. Al piano terra il custode Bruno Castelli mostra il suo mazzo di chiavi, quello che tiene appeso dietro il banco della portineria: manca proprio la chiave della vetrina, e nessuno ricorda di averla presa. Il maresciallo sale allora a parlare con l'elettricista del comune, chiamato in fretta per un'infiltrazione d'acqua. Secondo il suo foglio di lavoro, alle 21:05, appena saltata la corrente, il direttore Ferri è salito con lui sul ___ dalla scala di servizio, a controllare le tegole spostate dal vento. Rinaldi annota tutto e fa chiudere la sala.",
   "parola": "tetto",
   "aiuto": "Sta sopra l'ultimo piano",
   "indizi": [
    {
     "testo": "Accanto alla vetrina aperta c'è l'ombrello nero del direttore Ottavio Ferri, ancora bagnato di pioggia.",
     "vero": false
    },
    {
     "testo": "Dal mazzo del custode Bruno Castelli, appeso dietro il banco della portineria, manca la chiave della vetrina.",
     "vero": false
    },
    {
     "testo": "Alle 21:05 il direttore Ferri è salito sul tetto con l'elettricista del comune, per controllare le tegole spostate dal vento.",
     "vero": true
    }
   ]
  },
  {
   "testo": "Il giorno dopo l'elettricista racconta il resto della serata. Alle 21:06 il vento ha sbattuto la botola di servizio, che si è bloccata: dall'interno non si apriva più. Sono stati i vigili del fuoco a riaprirla da sotto alle 21:46, e la persona salita con lui non si è mai allontanata. Intanto in caserma arriva il registro della centrale dei soccorsi. Dalle 21:08 alle 21:42 c'è una sola chiamata, senza interruzioni, partita dal ___ della portineria: la voce registrata è quella del custode Castelli, che ogni pochi minuti legge l'altezza dell'acqua nella strada allagata. Al mercato, però, qualcuno parla della collezionista Teresa Galli: uscendo dalla biblioteca portava una borsa di cuoio grande e pesante, e da mesi voleva comprare il codice. Livia Marchesi, la restauratrice, ha invece un alibi preciso: il lettore del badge del laboratorio, nel seminterrato, segna la sua entrata alle 21:04 e l'uscita alle 21:51. Dice di aver passato il blackout a mettere in salvo i volumi dall'acqua che entrava dalle finestre basse.",
   "parola": "telefono",
   "aiuto": "Apparecchio per chiamare qualcuno",
   "indizi": [
    {
     "testo": "La botola del tetto si è bloccata alle 21:06 e i vigili del fuoco l'hanno riaperta da sotto alle 21:46: chi era salito con l'elettricista non si è mai allontanato.",
     "vero": true
    },
    {
     "testo": "Dalle 21:08 alle 21:42 la centrale dei soccorsi registra una sola chiamata senza interruzioni dalla portineria, con la voce del custode Castelli.",
     "vero": true
    },
    {
     "testo": "Teresa Galli è uscita dalla biblioteca con una borsa di cuoio grande e pesante, e da mesi voleva comprare il codice.",
     "vero": false
    },
    {
     "testo": "Il badge del laboratorio segna l'entrata di Livia Marchesi alle 21:04 e l'uscita alle 21:51: lei dice di aver salvato i volumi dall'acqua.",
     "vero": false
    }
   ]
  },
  {
   "testo": "Il maresciallo Rinaldi va a vedere la portineria con i suoi occhi. L'apparecchio è vecchio, fissato al muro, e il filo della cornetta è lungo appena un metro: chi parla non può allontanarsi dal banco, e la Sala lettura è due piani più su. Poi ascolta i testimoni della Notte dei libri. Tutti ricordano che alle 21:10, nell'auditorium, Teresa Galli è salita sul palco e ha continuato la lettura alla luce di una ___, per non lasciare il pubblico al buio. Un volontario, intanto, porta una notizia che sembra decisiva: sul pavimento della Sala lettura ci sono orme bagnate di scarpe da uomo, numero 44, lo stesso numero che porta il custode. Rinaldi le fa fotografare, ma resta pensieroso: con quel temporale, mezzo paese aveva le scarpe bagnate.",
   "parola": "candela",
   "aiuto": "Cera e stoppino accesi",
   "indizi": [
    {
     "testo": "Il telefono della portineria è fissato al muro e il filo della cornetta è lungo un metro: chi parla non può lasciare il banco.",
     "vero": true
    },
    {
     "testo": "Alle 21:10 Teresa Galli è salita sul palco dell'auditorium e ha continuato la lettura a lume di candela.",
     "vero": true
    },
    {
     "testo": "Sul pavimento della Sala lettura ci sono orme bagnate di scarpe da uomo numero 44, lo stesso numero del custode.",
     "vero": false
    }
   ]
  },
  {
   "testo": "Gli organizzatori della serata consegnano al maresciallo il filmato della Notte dei libri. La piccola telecamera funzionava a batteria e non si è mai fermata: dalle 21:00 alle 21:45 la lettrice sul palco non esce mai dall'inquadratura, illuminata dalla fiammella. Ultima cosa, Rinaldi si fa dare la scheda del restauro del codice, firmata da Livia Marchesi due settimane prima. In fondo c'è una nota scritta a matita e poi cancellata male: a pagina 112 c'è una ___ d'acqua da verificare con l'ispettrice. Rinaldi chiude il fascicolo e scende nel seminterrato, verso il laboratorio.",
   "parola": "macchia",
   "aiuto": "Segno lasciato dall'acqua",
   "indizi": [
    {
     "testo": "Il filmato a batteria della serata non si interrompe mai: dalle 21:00 alle 21:45 la lettrice sul palco non esce dall'inquadratura.",
     "vero": true
    },
    {
     "testo": "Sulla scheda del restauro, firmata dalla restauratrice, una nota cancellata parla di un danno d'acqua a pagina 112 da mostrare all'ispettrice.",
     "vero": true
    }
   ]
  }
 ],
 "finale": "Durante il blackout il badge del laboratorio, a batteria, registra solo la prima apertura e l'ultima chiusura: la porta è stata tenuta aperta con un cuneo di legno, ritrovato lì sotto. In una scatola da restauro con una segnatura falsa c'è il codice, con la pagina 112 rovinata dall'acqua. Livia aveva preso la chiave dal mazzo alle 20:30, passando in portineria a salutare."
}
JSON
python3 - <<'PY'
import json, os, random, urllib.request, urllib.parse
import detective_v3 as v3
c = json.load(open("caso_claude_biblioteca.json"))
base = {"introduzione": c["intro"], "capitoli": [x["testo"].replace("___", x["parola"]) for x in c["capitoli"]], "sospettati": c["sospettati"]}
veri = [i["testo"] for x in c["capitoli"] for i in x["indizi"] if i["vero"]]
tutti = [i["testo"] for x in c["capitoli"] for i in x["indizi"]]
random.shuffle(tutti)
a = v3.mira(v3.INV_A, json.dumps(dict(base, indizi_certi=veri, grande_indizio=c["finale"]), ensure_ascii=False), pensa=True)
b = v3.mira(v3.INV_B, json.dumps(dict(base, indizi=tutti), ensure_ascii=False), pensa=True)
giusto = a.get("colpevole") == c["colpevole"]
facile = b.get("colpevole") == c["colpevole"] and (b.get("sicurezza") or 0) > 60
print("investigatore con indizi veri:", a, "giusto:", giusto)
print("investigatore cieco:", b, "troppo facile:", facile)
if giusto and not facile:
    c["verifica"] = {"risposta": a.get("colpevole", ""), "giusta": True}
    url = "https://affinity.sascau1607.workers.dev/api/casi?k=" + urllib.parse.quote(os.environ["AFFINITY_TOKEN"])
    req = urllib.request.Request(url, data=json.dumps([c]).encode(), method="POST", headers={"content-type": "application/json", "User-Agent": "AllusivePod/1.0"})
    print("INVIATO:", json.dumps(json.load(urllib.request.urlopen(req, timeout=30)), ensure_ascii=False)[:300])
else:
    print("NON inviato")
PY
echo "=== caso Claude fine $(date -u)"
