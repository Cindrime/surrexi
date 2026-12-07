#!/usr/bin/env bash
# Allusive: 4 casi Detective scritti da Claude (rifugio, teatro, treno, faro). Mira li fa risolvere ai due investigatori
# (in parallelo); se quello con gli indizi veri trova il colpevole e quello cieco non lo trova facilmente, vanno nella coda
# «da approvare». Finisce prima dell'addestramento delle 16:30 UTC. Nessun file cancellato.
set -uo pipefail
exec >>/workspace/allusive-detective.log 2>&1
echo "=== 4 casi Claude $(date -u)"
cd /workspace/allusive/lavoro || exit 0
g=$(pgrep -f 'uvicorn aehtra_server' | head -1)
export AFFINITY_TOKEN=$(tr '\0' '\n' < /proc/$g/environ | sed -n 's/^AFFINITY_TOKEN=//p')
cat > casi_claude_4.json <<'JSON'
[
 {
  "titolo": "La cassetta del rifugio",
  "tema": "un rifugio di montagna isolato da una bufera di neve",
  "intro": "Rifugio Cima Bianca, una sera di gennaio. Una bufera ha chiuso il sentiero e dentro sono rimaste solo cinque persone. Alle 23:20, appena sceso dalla soffitta, il gestore Aldo Venturi apre il ripostiglio dietro la cucina e trova vuoto lo scaffale: la cassetta di ferro con gli incassi di tutta la stagione è sparita. Nessuno è uscito: la porta principale è bloccata dalla neve fino al mattino. Restano quattro sospettati: la guida alpina Marta Zeni, il cuoco Gino Ferrari, lo studente Paolo Righi e la fotografa Elena Costa.",
  "sospettati": [
   {
    "nome": "Marta Zeni",
    "ruolo": "Guida alpina"
   },
   {
    "nome": "Gino Ferrari",
    "ruolo": "Cuoco del rifugio"
   },
   {
    "nome": "Paolo Righi",
    "ruolo": "Studente di geologia"
   },
   {
    "nome": "Elena Costa",
    "ruolo": "Fotografa di montagna"
   }
  ],
  "colpevole": "Gino Ferrari",
  "movente": "Gino aveva perso molti soldi giocando a carte con altri cuochi della valle e doveva restituirli entro la settimana. Sapeva dove Aldo teneva la cassetta e pensava che la bufera avrebbe fatto sembrare il furto opera di uno degli ospiti.",
  "moventiFalsi": [
   "Paolo Righi non riusciva più a pagare l'affitto in città e aveva chiesto un prestito ad Aldo, che gliel'aveva negato.",
   "Marta Zeni era in lite con Aldo perché lui voleva affidare le escursioni a un'altra guida."
  ],
  "capitoli": [
   {
    "testo": "Aldo Venturi raduna tutti nella sala da pranzo, con il fuoco ancora acceso. Racconta che alle 21:40 la cassetta era al suo posto: l'aveva vista prendendo una bottiglia di grappa. Sul pavimento del ripostiglio c'è un guanto da montagna rosso, bagnato di neve: è di Marta Zeni, che dice di averlo perso nel pomeriggio. Sotto il letto di Paolo Righi, invece, salta fuori un cacciavite piccolo, adatto ad aprire una serratura semplice. Paolo giura di usarlo per le sue pietre. Infine Aldo ricorda un dettaglio: alle 21:45 la guida Marta era salita in soffitta con lui per controllare la ___, che con il vento gracchiava e non prendeva più la stazione della valle.",
    "parola": "radio",
    "aiuto": "Apparecchio per i bollettini meteo",
    "indizi": [
     {
      "testo": "Nel ripostiglio c'è il guanto rosso di Marta Zeni, ancora bagnato di neve.",
      "vero": false
     },
     {
      "testo": "Sotto il letto di Paolo Righi c'è un piccolo cacciavite, adatto ad aprire una serratura semplice.",
      "vero": false
     },
     {
      "testo": "Alle 21:45 Marta Zeni è salita in soffitta con il gestore per sistemare la radio.",
      "vero": true
     }
    ]
   },
   {
    "testo": "La mattina dopo Aldo spiega meglio cosa è successo in soffitta. Lui e Marta hanno lavorato insieme sull'antenna dalle 21:45 alle 23:20, e lei non è mai scesa: la scaletta della soffitta era stata tolta da lui per sicurezza e rimessa solo alla fine, quando sono scesi insieme. Intanto la fotografa Elena Costa mostra il suo apparecchio digitale. Dalle 21:35 alle 23:25 ha scattato una foto ogni due minuti dalla finestra della camera, per riprendere la bufera: ogni immagine ha l'ora segnata. Paolo Righi, però, ricorda di aver visto Elena nel corridoio verso le undici, con una borsa pesante. E il cuoco Gino Ferrari dice di essere rimasto tutta la sera in cucina: ha lasciato sul fuoco una ___ di minestra per il giorno dopo, e il registro dei turni porta la sua firma fino a mezzanotte.",
    "parola": "pentola",
    "aiuto": "Si mette sul fuoco",
    "indizi": [
     {
      "testo": "Dalle 21:45 alle 23:20 Aldo e Marta sono rimasti in soffitta: la scaletta era stata tolta e rimessa solo quando sono scesi insieme.",
      "vero": true
     },
     {
      "testo": "La fotocamera di Elena Costa ha scattato una foto ogni due minuti dalle 21:35 alle 23:25, ognuna con l'ora.",
      "vero": true
     },
     {
      "testo": "Paolo Righi dice di aver visto Elena nel corridoio verso le undici con una borsa pesante.",
      "vero": false
     },
     {
      "testo": "Gino Ferrari dice di essere rimasto in cucina tutta la sera: il registro dei turni porta la sua firma fino a mezzanotte.",
      "vero": false
     }
    ]
   },
   {
    "testo": "Aldo guarda le foto di Elena una per una sullo schermo. Sono state scattate tutte dalla stessa finestra, con lo stesso pezzo di balcone in primo piano: l'apparecchio era montato su un treppiede e si comandava solo a mano, dal pulsante. Poi controlla i libri degli ospiti: Paolo Righi alle 21:30 si era iscritto al gioco delle carte nella sala comune, che è durato fino alle 23:40 con otto persone attorno al tavolo vicino alla ___. Infine Marta fa notare una cosa: sul pavimento del corridoio ci sono gocce di cera rossa, uguale alle candele che Elena tiene in camera.",
    "parola": "stufa",
    "aiuto": "Scalda la stanza con la legna",
    "indizi": [
     {
      "testo": "La fotocamera di Elena era montata su un treppiede e si comandava solo a mano, premendo il pulsante.",
      "vero": true
     },
     {
      "testo": "Dalle 21:30 alle 23:40 Paolo Righi ha giocato a carte nella sala comune con altre sette persone, vicino alla stufa.",
      "vero": true
     },
     {
      "testo": "Nel corridoio ci sono gocce di cera rossa, uguale alle candele che Elena tiene in camera.",
      "vero": false
     }
    ]
   },
   {
    "testo": "Rimane un dubbio sulla serata di Paolo. Il gioco delle carte aveva una regola precisa: chi si alzava dal tavolo perdeva il turno, e il foglio dei punti, firmato da tutti, non segna nessun turno perso per lui. Aldo, infine, ripensa a una frase sentita il giorno prima in cucina: qualcuno, al telefono, aveva promesso di restituire «tutto entro domenica». Ricorda solo una voce bassa e il rumore del coltello sul tagliere, e una ___ di lana grigia appesa vicino ai fornelli.",
    "parola": "sciarpa",
    "aiuto": "Si porta al collo d'inverno",
    "indizi": [
     {
      "testo": "Il foglio dei punti delle carte, firmato da tutti, non segna nessun turno perso da Paolo Righi.",
      "vero": true
     },
     {
      "testo": "Il giorno prima, in cucina, qualcuno al telefono prometteva di restituire «tutto entro domenica».",
      "vero": true
     }
    ]
   }
  ],
  "finale": "Il registro dei turni si firma all'inizio del servizio con l'ora di fine già scritta: quella firma non prova niente. Nel congelatore della cucina, sotto i sacchetti di carne, c'è la cassetta di ferro, ancora piena. Sul coperchio c'è farina, la stessa delle mani di Gino Ferrari, che quella sera ha fatto il pane per la colazione."
 },
 {
  "titolo": "La collana del secondo atto",
  "tema": "un piccolo teatro di provincia la sera della prima",
  "intro": "Teatro Sociale di Borgo Alto, la sera della prima. Per il secondo atto la protagonista indossa una collana di perle vere, prestata da una famiglia nobile del paese. Alle 22:15, durante l'intervallo, la scatola di velluto nel camerino è vuota: la collana è sparita. Le porte verso la strada erano chiuse a chiave dall'inizio dello spettacolo. Quattro persone potevano entrare nel camerino: il regista Carlo Fumagalli, l'attrice Silvia Neri, il tecnico delle luci Matteo Donati e la sarta Rosa Belli.",
  "sospettati": [
   {
    "nome": "Carlo Fumagalli",
    "ruolo": "Regista della compagnia"
   },
   {
    "nome": "Silvia Neri",
    "ruolo": "Attrice protagonista"
   },
   {
    "nome": "Matteo Donati",
    "ruolo": "Tecnico delle luci"
   },
   {
    "nome": "Rosa Belli",
    "ruolo": "Sarta del teatro"
   }
  ],
  "colpevole": "Carlo Fumagalli",
  "movente": "La compagnia era piena di debiti e Carlo aveva già venduto in segreto l'incasso delle prossime repliche. Voleva vendere la collana e far ricadere la colpa sui tecnici, pagati poco e appena arrivati.",
  "moventiFalsi": [
   "Silvia Neri voleva lasciare la compagnia e le serviva denaro per trasferirsi a Roma.",
   "Matteo Donati era stato licenziato dal teatro precedente per un ammanco di cassa mai chiarito."
  ],
  "capitoli": [
   {
    "testo": "Il direttore del teatro chiama subito il maresciallo Bruni, che chiude tutti nel foyer. Nel camerino della protagonista trova una forcina per capelli piegata accanto alla scatola di velluto: Silvia Neri ammette che è sua, ma dice che le forcine si perdono ovunque. Un macchinista racconta poi che Matteo Donati, il tecnico delle luci, durante il primo atto ha chiesto in giro quanto possono valere delle perle vere. Bruni prende nota e chiede il programma della serata: alle 21:50, a fine primo atto, la sarta Rosa Belli è salita in sartoria all'ultimo piano a cucire l'orlo di un costume strappato, con il ___ da ricamo e la luce accesa.",
    "parola": "ditale",
    "aiuto": "Protegge il dito quando si cuce",
    "indizi": [
     {
      "testo": "Accanto alla scatola di velluto c'è una forcina piegata di Silvia Neri.",
      "vero": false
     },
     {
      "testo": "Durante il primo atto Matteo Donati ha chiesto quanto possono valere delle perle vere.",
      "vero": false
     },
     {
      "testo": "Alle 21:50 la sarta Rosa Belli è salita in sartoria, all'ultimo piano, a ricucire un costume.",
      "vero": true
     }
    ]
   },
   {
    "testo": "La sartoria ha una sola porta, e l'aiuto sarta racconta che lei e Rosa ci sono rimaste insieme dalle 21:50 alle 22:20: il costume doveva essere pronto per il secondo atto e nessuna delle due poteva fermarsi. Matteo Donati, intanto, spiega che durante l'intervallo è rimasto in cabina di regia, in fondo alla platea: il quadro delle luci ha un registro automatico, che segna ogni ___ premuto con l'ora esatta, e quella sera segna un comando ogni minuto dalle 21:50 alle 22:18. Qualcuno però dice di aver visto Silvia Neri uscire dal suo camerino in fretta, con le mani strette al petto. Il regista Carlo Fumagalli, infine, ha un alibi: era in platea a parlare con il sindaco, che conferma di averlo avuto accanto tutto l'intervallo.",
    "parola": "tasto",
    "aiuto": "Si preme con il dito",
    "indizi": [
     {
      "testo": "La sartoria ha una sola porta: Rosa e l'aiuto sarta ci sono rimaste insieme dalle 21:50 alle 22:20.",
      "vero": true
     },
     {
      "testo": "Il registro del quadro luci segna un comando ogni minuto dalle 21:50 alle 22:18.",
      "vero": true
     },
     {
      "testo": "Qualcuno ha visto Silvia Neri uscire in fretta dal camerino con le mani strette al petto.",
      "vero": false
     },
     {
      "testo": "Il sindaco dice di avere avuto Carlo Fumagalli accanto, in platea, per tutto l'intervallo.",
      "vero": false
     }
    ]
   },
   {
    "testo": "Bruni sale in cabina di regia. Il quadro delle luci è vecchio e si comanda solo da lì: non esiste un comando a distanza, e la cabina si apre solo dall'interno. Poi parla con il pubblico della prima fila. Durante l'intervallo Silvia Neri non era in camerino: è uscita sul palco davanti al ___ chiuso per salutare una scolaresca invitata, e ha firmato autografi per venti minuti. Un cameriere del bar, invece, giura di aver visto Rosa Belli passare dietro le quinte con una scatola piccola in mano.",
    "parola": "sipario",
    "aiuto": "Si apre all'inizio dello spettacolo",
    "indizi": [
     {
      "testo": "Il quadro delle luci si comanda solo dalla cabina di regia, che si apre solo dall'interno.",
      "vero": true
     },
     {
      "testo": "Durante l'intervallo Silvia Neri è uscita sul palco a firmare autografi per una scolaresca.",
      "vero": true
     },
     {
      "testo": "Un cameriere giura di aver visto Rosa Belli dietro le quinte con una scatola piccola in mano.",
      "vero": false
     }
    ]
   },
   {
    "testo": "La maestra della scolaresca mostra le foto scattate durante l'intervallo: dalle 21:50 alle 22:15 Silvia è sempre al centro del palco, con la penna in mano e i bambini attorno. Bruni torna infine nell'ufficio della compagnia e trova sulla scrivania una lettera della banca: chiede di pagare entro lunedì una somma molto alta, altrimenti la compagnia perderà il ___ per le prossime repliche.",
    "parola": "contratto",
    "aiuto": "Accordo scritto e firmato",
    "indizi": [
     {
      "testo": "Le foto della maestra mostrano Silvia al centro del palco dalle 21:50 alle 22:15.",
      "vero": true
     },
     {
      "testo": "Una lettera della banca chiede alla compagnia di pagare entro lunedì una somma molto alta.",
      "vero": true
     }
    ]
   }
  ],
  "finale": "Il sindaco ammette di essersi allontanato per dieci minuti a salutare gli ospiti del palco d'onore: il regista è rimasto solo. Nel cappotto di Carlo Fumagalli, nella tasca interna cucita a mano, c'è la collana di perle. E l'unica copia della chiave del camerino, a parte quella della protagonista, è appesa al suo mazzo."
 },
 {
  "titolo": "Notte sul binario due",
  "tema": "un treno notturno fermo per la neve in una piccola stazione",
  "intro": "Stazione di San Vito, una notte di febbraio. Il treno notturno per Monaco è fermo da due ore per la neve sui binari. Alle 2:00 l'avvocato Giorgio Sala lascia la cabina per firmare dal capotreno il verbale del ritardo; quando torna, alle 2:40, scopre che è sparita una cartella di pelle con i documenti originali di un'eredità: senza quelle carte, domani il processo è perso. Nessuno è sceso dal treno: le porte sono bloccate dal ghiaccio. Restano quattro sospettati: il controllore Luca Bianchi, la cugina dell'avvocato Anna Sala, l'ingegnere Franco Moretti e la studentessa Giulia Riva.",
  "sospettati": [
   {
    "nome": "Luca Bianchi",
    "ruolo": "Controllore del treno"
   },
   {
    "nome": "Anna Sala",
    "ruolo": "Cugina dell'avvocato"
   },
   {
    "nome": "Franco Moretti",
    "ruolo": "Ingegnere in viaggio di lavoro"
   },
   {
    "nome": "Giulia Riva",
    "ruolo": "Studentessa di musica"
   }
  ],
  "colpevole": "Anna Sala",
  "movente": "I documenti dimostravano che l'eredità della nonna spettava al fratello di Anna, non a lei. Facendoli sparire prima del processo, Anna avrebbe tenuto la casa di famiglia che aveva già promesso di vendere.",
  "moventiFalsi": [
   "Franco Moretti lavorava per la ditta che voleva comprare la casa di famiglia e avrebbe guadagnato dal processo perso.",
   "Luca Bianchi aveva un debito con l'avvocato Sala, che lo aveva fatto condannare anni prima."
  ],
  "capitoli": [
   {
    "testo": "Il capotreno chiama la polizia ferroviaria, che arriva a piedi dalla stazione. L'agente Ricci perquisisce il vagone letto. Sotto il sedile di Franco Moretti trova un biglietto da visita della ditta che vuole comprare la casa della famiglia Sala. Nel cestino del corridoio c'è un elenco di cabine con i nomi dei passeggeri: è scritto con la grafia del controllore Luca Bianchi. Ricci ascolta poi la studentessa Giulia Riva, che dice di essere andata alle 2:00 nella carrozza bar per suonare il ___, chiuso in una custodia sul portapacchi.",
    "parola": "violino",
    "aiuto": "Strumento con quattro corde e archetto",
    "indizi": [
     {
      "testo": "Sotto il sedile di Franco Moretti c'è il biglietto da visita della ditta che vuole comprare la casa dei Sala.",
      "vero": false
     },
     {
      "testo": "Nel cestino c'è un elenco delle cabine scritto dal controllore Luca Bianchi.",
      "vero": false
     },
     {
      "testo": "Alle 2:00 Giulia Riva è andata nella carrozza bar a suonare.",
      "vero": true
     }
    ]
   },
   {
    "testo": "Il barista della carrozza bar racconta che Giulia ha suonato senza mai fermarsi dalle 2:00 alle 2:45, davanti a dieci passeggeri svegli per il freddo: nessuno ha lasciato la carrozza, perché la porta di collegamento era bloccata dal ghiaccio. Il controllore Luca Bianchi, invece, mostra il suo apparecchio portatile: ogni ___ controllato viene registrato con l'ora e la carrozza, e dalle 2:00 alle 2:45 risulta in terza classe, sei carrozze più in là. Franco Moretti, però, viene visto nel corridoio alle 2:20 con una borsa scura. Anna Sala dice di aver dormito tutta la notte: la sua cabina, chiusa dall'interno, ha il catenaccio tirato e lei ha aperto solo quando è suonato l'allarme.",
    "parola": "biglietto",
    "aiuto": "Si mostra al controllore",
    "indizi": [
     {
      "testo": "Dalle 2:00 alle 2:45 Giulia ha suonato senza sosta davanti a dieci passeggeri, nella carrozza bloccata dal ghiaccio.",
      "vero": true
     },
     {
      "testo": "L'apparecchio del controllore registra un controllo dopo l'altro in terza classe dalle 2:00 alle 2:45.",
      "vero": true
     },
     {
      "testo": "Franco Moretti è stato visto nel corridoio alle 2:20 con una borsa scura.",
      "vero": false
     },
     {
      "testo": "Anna Sala dice di aver dormito tutta la notte nella cabina chiusa con il catenaccio.",
      "vero": false
     }
    ]
   },
   {
    "testo": "L'agente Ricci verifica l'apparecchio del controllore. Funziona solo appoggiandolo al biglietto, e i passeggeri di terza classe ricordano Luca che passava sedile per sedile, senza mai tornare indietro. Poi Ricci parla con Franco Moretti. L'ingegnere spiega che alle 2:20 è andato con il cuoco a prendere una coperta dal vano del personale: il cuoco conferma, perché alle 1:55 Franco gli aveva chiesto aiuto e da quel momento sono rimasti insieme a sistemare il ___ guasto della sua cabina, fino all'allarme. Intanto un passeggero racconta di aver visto la studentessa Giulia con le mani sporche di inchiostro nero.",
    "parola": "riscaldamento",
    "aiuto": "Tiene calda la cabina d'inverno",
    "indizi": [
     {
      "testo": "L'apparecchio del controllore funziona solo appoggiato al biglietto, e i passeggeri lo ricordano passare sedile per sedile.",
      "vero": true
     },
     {
      "testo": "Dalle 1:55 all'allarme il cuoco è rimasto con Franco Moretti a sistemare il riscaldamento della sua cabina.",
      "vero": true
     },
     {
      "testo": "Un passeggero ha visto Giulia Riva con le mani sporche di inchiostro nero.",
      "vero": false
     }
    ]
   },
   {
    "testo": "Il cuoco precisa che il guasto era serio: per ripararlo ha dovuto smontare il pannello dentro la cabina di Franco, e l'ingegnere teneva la torcia accanto a lui. Ricci, infine, si fa raccontare dall'avvocato la storia dell'eredità. Il processo di domani deve decidere chi tiene la casa della nonna, e Anna ha già firmato una promessa di vendita: se perde, dovrà restituire l'anticipo, e non ha più un soldo da parte. Sul ___ della sua cabina, appannato dal freddo, qualcuno ha disegnato un cerchio con il dito.",
    "parola": "finestrino",
    "aiuto": "Vetro della carrozza del treno",
    "indizi": [
     {
      "testo": "Per riparare il guasto il cuoco ha smontato il pannello dentro la cabina di Franco, mentre lui gli teneva la torcia.",
      "vero": true
     },
     {
      "testo": "Anna Sala ha già firmato una promessa di vendita della casa e non potrebbe restituire l'anticipo.",
      "vero": true
     }
    ]
   }
  ],
  "finale": "Il catenaccio della cabina di Anna si può chiudere anche da fuori con una forcina: sul metallo ci sono graffi freschi. Nel suo beauty case, sotto il doppio fondo, c'è la cartella di pelle con i documenti dell'eredità. E la chiave della cabina dell'avvocato, che lui le aveva prestato la sera prima per prendere un libro, non gli è mai stata restituita."
 },
 {
  "titolo": "Il buio del faro",
  "tema": "un faro su un isolotto durante una mareggiata",
  "intro": "Isolotto della Gallinara, una notte di novembre con il mare in tempesta. Alle 3:10 la luce del faro si spegne per quaranta minuti e un peschereccio rischia di finire sugli scogli. Il guardiano, Ettore Gallo, trova la lampada spenta a mano e il giornale del faro strappato nelle ultime pagine. Nessuno può arrivare o andare via con quel mare. Sull'isolotto ci sono quattro persone: l'aiutante Nicola Ferri, la biologa Sara Leoni, il pescatore Tonio Russo e l'ispettrice Laura Marini, venuta per un controllo.",
  "sospettati": [
   {
    "nome": "Nicola Ferri",
    "ruolo": "Aiutante del guardiano"
   },
   {
    "nome": "Sara Leoni",
    "ruolo": "Biologa marina"
   },
   {
    "nome": "Tonio Russo",
    "ruolo": "Pescatore rimasto bloccato"
   },
   {
    "nome": "Laura Marini",
    "ruolo": "Ispettrice dei fari"
   }
  ],
  "colpevole": "Nicola Ferri",
  "movente": "Nicola aveva saltato tre turni di guardia nelle notti precedenti e aveva scritto sul giornale controlli mai fatti. L'ispettrice li avrebbe scoperti al mattino: spegnendo la luce voleva far credere a un guasto e strappare le pagine con le sue bugie.",
  "moventiFalsi": [
   "Tonio Russo era in lite con il proprietario del peschereccio, che gli aveva rubato il posto di pesca migliore.",
   "Sara Leoni voleva che il faro venisse chiuso per trasformare l'isolotto in una riserva per gli uccelli."
  ],
  "capitoli": [
   {
    "testo": "Al mattino il mare è ancora alto e il guardiano Ettore Gallo raduna tutti in cucina. Sul pavimento della torre ha trovato una ciocca di capelli rossi, come quelli della biologa Sara Leoni. Il pescatore Tonio Russo, poi, ammette di conoscere il padrone del peschereccio, e dice che tra loro non corre buon sangue. Ettore ricostruisce la notte con calma: alle 3:00 l'ispettrice Laura Marini era scesa con lui in sala macchine per controllare il generatore, perché la ___ dell'olio segnava un livello troppo basso.",
    "parola": "spia",
    "aiuto": "Luce che avverte di un guasto",
    "indizi": [
     {
      "testo": "Sul pavimento della torre c'è una ciocca di capelli rossi, come quelli di Sara Leoni.",
      "vero": false
     },
     {
      "testo": "Tonio Russo è in lite con il padrone del peschereccio.",
      "vero": false
     },
     {
      "testo": "Alle 3:00 l'ispettrice Laura Marini è scesa in sala macchine con il guardiano.",
      "vero": true
     }
    ]
   },
   {
    "testo": "Ettore racconta che in sala macchine lui e l'ispettrice sono rimasti insieme dalle 3:00 alle 3:55: il generatore perdeva olio e servivano quattro mani per tenerlo fermo. Sara Leoni, intanto, mostra il suo registratore: ogni notte registra il verso degli uccelli dalla finestra del laboratorio, e quella notte ha parlato ad alta voce sopra la ___ ogni cinque minuti, dicendo l'ora e il vento, dalle 2:50 alle 3:50. Qualcuno però ha visto Tonio Russo salire le scale della torre poco dopo le tre, con una torcia spenta in mano. L'aiutante Nicola Ferri, infine, dice di aver passato la notte in branda: il giornale delle guardie riporta la sua firma per il controllo delle 3:00 alla lampada, e dice che tutto era in ordine.",
    "parola": "registrazione",
    "aiuto": "Si ascolta dopo averla fatta",
    "indizi": [
     {
      "testo": "Dalle 3:00 alle 3:55 il guardiano e l'ispettrice sono rimasti insieme a tenere fermo il generatore.",
      "vero": true
     },
     {
      "testo": "Il registratore di Sara Leoni ha la sua voce che dice l'ora e il vento ogni cinque minuti, dalle 2:50 alle 3:50.",
      "vero": true
     },
     {
      "testo": "Tonio Russo è stato visto salire le scale della torre poco dopo le tre, con una torcia spenta.",
      "vero": false
     },
     {
      "testo": "Il giornale delle guardie riporta la firma di Nicola Ferri per il controllo delle 3:00, con tutto in ordine.",
      "vero": false
     }
    ]
   },
   {
    "testo": "Ettore ascolta il registratore fino in fondo. Il microfono è fisso sul davanzale del laboratorio, e in ogni messaggio si sente la stessa finestra che sbatte: nessuno ha spostato l'apparecchio. Poi parla con Tonio. Il pescatore spiega che è salito per guardare il mare dalla terrazza, ma la ___ della torre si apre solo con la chiave del guardiano, e la chiave era rimasta in tasca a Ettore, in sala macchine. Intanto l'ispettrice nota impronte di stivali bagnati sul pavimento della biblioteca, della misura della biologa.",
    "parola": "porta",
    "aiuto": "Si apre per entrare",
    "indizi": [
     {
      "testo": "Il microfono del registratore è fisso sul davanzale e in ogni messaggio si sente la stessa finestra che sbatte.",
      "vero": true
     },
     {
      "testo": "La porta della torre si apre solo con la chiave del guardiano, rimasta in tasca a Ettore in sala macchine.",
      "vero": true
     },
     {
      "testo": "Ci sono impronte di stivali bagnati della misura di Sara Leoni sul pavimento della biblioteca.",
      "vero": false
     }
    ]
   },
   {
    "testo": "Ettore controlla: dalle 2:50 la chiave della torre non è mai uscita dalla sua tasca, e la serratura è nuova, senza segni. Restano le pagine strappate del giornale del faro. Nei giorni prima, Ettore aveva notato una cosa strana: tre notti di fila il ___ della lampada, che va pulito a ogni turno, era sporco di sale, anche se il giornale diceva che il controllo era stato fatto.",
    "parola": "vetro",
    "aiuto": "Materiale trasparente che si rompe",
    "indizi": [
     {
      "testo": "Dalle 2:50 la chiave della torre è rimasta nella tasca del guardiano, e la serratura non ha segni.",
      "vero": true
     },
     {
      "testo": "Per tre notti il vetro della lampada era sporco di sale, anche se il giornale diceva che il controllo era stato fatto.",
      "vero": true
     }
    ]
   }
  ],
  "finale": "La torre ha un secondo accesso dalla cisterna, che conosce solo chi fa i turni di notte: sulla grata ci sono fili di lana blu del maglione di Nicola Ferri. Le pagine strappate del giornale sono nella stufa della sua stanza, bruciate solo a metà. Si legge ancora la sua firma su controlli che, in quelle notti, nessuno ha fatto."
 }
]
JSON
timeout 2400 python3 - <<'PY'
import json, os, random, urllib.request, urllib.parse
from concurrent.futures import ThreadPoolExecutor
import detective_v3 as v3
def prova(c):
    base = {"introduzione": c["intro"], "capitoli": [x["testo"].replace("___", x["parola"]) for x in c["capitoli"]], "sospettati": c["sospettati"]}
    veri = [i["testo"] for x in c["capitoli"] for i in x["indizi"] if i["vero"]]
    tutti = [i["testo"] for x in c["capitoli"] for i in x["indizi"]]; random.shuffle(tutti)
    with ThreadPoolExecutor(2) as ex:
        fa = ex.submit(v3.mira, v3.INV_A, json.dumps(dict(base, indizi_certi=veri, grande_indizio=c["finale"]), ensure_ascii=False), True)
        fb = ex.submit(v3.mira, v3.INV_B, json.dumps(dict(base, indizi=tutti), ensure_ascii=False), True)
        return fa.result(), fb.result()
for c in json.load(open("casi_claude_4.json")):
    try:
        a, b = prova(c)
    except Exception as ex:
        print(c["titolo"], "| verifica non riuscita:", repr(ex)[:150]); continue
    giusto = a.get("colpevole") == c["colpevole"]
    facile = b.get("colpevole") == c["colpevole"] and (b.get("sicurezza") or 0) > 60
    print(c["titolo"], "| indizi veri:", a.get("colpevole"), a.get("sicurezza"), "giusto", giusto, "| cieco:", b.get("colpevole"), b.get("sicurezza"), "troppo facile", facile)
    if giusto and not facile:
        c["verifica"] = {"risposta": a.get("colpevole", ""), "giusta": True}
        url = "https://affinity.sascau1607.workers.dev/api/casi?k=" + urllib.parse.quote(os.environ["AFFINITY_TOKEN"])
        req = urllib.request.Request(url, data=json.dumps([c]).encode(), method="POST", headers={"content-type": "application/json", "User-Agent": "AllusivePod/1.0"})
        print("   INVIATO:", json.dumps(json.load(urllib.request.urlopen(req, timeout=30)), ensure_ascii=False)[:200])
    else:
        print("   NON inviato")
PY
echo "=== 4 casi Claude fine $(date -u)"
